"""Serve an RSS 2.0 fixture catalog and its actual book files on loopback."""

import argparse
import hashlib
import io
import time
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote, urlsplit
from xml.etree import ElementTree as ET
from zipfile import ZipFile, ZipInfo

from fixtures import generate, rich_footnote_epub


HOST = "127.0.0.1"
DEFAULT_PORT = 17831
DEFAULT_OUTPUT = Path(__file__).resolve().parents[3] / "release" / "format-test-feed"


@dataclass(frozen=True)
class Download:
    filename: str
    media_type: str
    body: bytes

    @property
    def path(self):
        return "/books/" + quote(self.filename, safe="")


def prepare(directory, origin):
    books = directory / "books"
    downloads = {}
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "SeaReader 多格式测试书库"
    ET.SubElement(channel, "link").text = origin + "/"
    ET.SubElement(channel, "description").text = "用于验证电子书订阅、下载、格式识别和导入的本机测试书源。"
    ET.SubElement(channel, "language").text = "zh-cn"

    for filename, title, media_type in generate(books):
        if Path(filename).name != filename or not filename:
            raise ValueError(f"Invalid fixture filename: {filename!r}")
        download = Download(filename, media_type, (books / filename).read_bytes())
        if not download.body or not media_type or download.path in downloads:
            raise ValueError(f"Empty or duplicate download: {filename!r}")
        downloads[download.path] = download
        url = origin + download.path
        item = ET.SubElement(channel, "item")
        if filename != "harbor-notes.xhtml" and title:
            ET.SubElement(item, "title").text = title
        ET.SubElement(item, "description").text = f"{filename} 电子书下载样本"
        ET.SubElement(item, "link").text = url
        ET.SubElement(item, "guid", isPermaLink="false").text = "urn:seareader:format-test:" + quote(filename, safe="")
        ET.SubElement(item, "enclosure", url=url, length=str(len(download.body)), type=download.media_type)

    ET.indent(rss)
    body = ET.tostring(rss, encoding="utf-8", xml_declaration=True)
    (directory / "feed.xml").write_bytes(body)
    return body, downloads


def handler_for(feed, downloads, download_faults=False):
    recovered = set()
    feed_etag = '"' + hashlib.sha256(feed).hexdigest() + '"'

    large_epub = None
    if download_faults:
        sample = downloads["/books/harbor-notes.epub"]
        buffer = io.BytesIO(sample.body)
        with ZipFile(buffer, "a") as archive:
            archive.writestr(ZipInfo("qa-padding.bin"), bytes(256 * 1024))
        large_epub = Download(sample.filename, sample.media_type, buffer.getvalue())

    class FormatFeedHandler(BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.serve_resource(head_only=True)

        def do_GET(self):
            self.serve_resource(head_only=False)

        def do_POST(self):
            parts = urlsplit(self.path).path.split("/")
            if download_faults and len(parts) == 4 and parts[1] == "faults" and parts[3] == "recover":
                recovered.add(parts[2])
                self.send_response(204)
                self.end_headers()
            else:
                self.send_error(404)

        def serve_resumable(self, sample, head_only, *, prefix=512, change_etag=False, delay=0.5, invalid_range=False):
            body = sample.body
            etag = '"' + hashlib.sha256(body).hexdigest() + '"'
            requested = self.headers.get("Range")
            start = 0
            if requested is not None:
                if not requested.startswith("bytes=") or not requested.endswith("-"):
                    self.send_error(416)
                    return
                start_value = requested[6:-1]
                if not start_value.isascii() or not start_value.isdecimal() or len(start_value) > 10:
                    self.send_error(416)
                    return
                start = int(start_value)
                if not 0 < start < len(body):
                    self.send_error(416)
                    return
            if start and prefix > 512 and etag not in (self.headers.get("If-Range"), self.headers.get("If-Match")):
                self.send_error(412)
                return
            if change_etag and start:
                # A changed representation is returned in full rather than appended to the old prefix.
                self.send_resource(body, sample.media_type, head_only, etag='"changed"')
                return
            if self.headers.get("If-Range") not in (None, etag):
                self.send_resource(body, sample.media_type, head_only, etag=etag)
                return
            if self.headers.get("If-Match") not in (None, etag):
                self.send_error(412)
                return
            self.send_response(206 if start else 200)
            self.send_header("Content-Type", sample.media_type)
            self.send_header("ETag", etag)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(len(body) - start))
            if start:
                reported_start = start + 1 if invalid_range else start
                self.send_header("Content-Range", f"bytes {reported_start}-{len(body) - 1}/{len(body)}")
                self.log_message("EPUB range requested at %d, advertised start %d", start, reported_start)
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            if not head_only:
                # A full GET always closes early. Only a nonzero range can finish the book.
                self.wfile.write(body[start:] if start else body[:prefix])
                if not start and prefix > 512:
                    self.wfile.flush()
                    self.log_message("Sent EPUB prefix of %d bytes for %s", prefix, self.path)
                    time.sleep(delay)

        def serve_fault(self, path, head_only):
            parts = path.split("/")
            if len(parts) != 4 or parts[1] != "faults":
                return False
            token, kind = parts[2:]
            if kind in ("retry-feed.xml", "handoff-feed.xml"):
                handoff = kind == "handoff-feed.xml"
                title = "Network handoff" if handoff else "Interrupted download"
                filename = "resumable-paused.epub" if handoff else "resumable.epub"
                rss = ET.Element("rss", version="2.0")
                channel = ET.SubElement(rss, "channel")
                ET.SubElement(channel, "title").text = title
                book = ET.SubElement(channel, "item")
                ET.SubElement(book, "title").text = f"{title} ({token})"
                ET.SubElement(book, "enclosure", url=filename, type="application/epub+zip")
                self.send_resource(ET.tostring(rss, encoding="utf-8"), "application/rss+xml; charset=utf-8", head_only)
                return True
            if kind in ("page.html", "page.epub"):
                self.send_resource(b"<html><body>Sample HTML page</body></html>", "text/html", head_only)
                return True
            if kind in ("masked.epub", "masked-text.epub", "masked.html"):
                if token in recovered and kind.endswith(".epub"):
                    sample = downloads["/books/harbor-notes.epub"]
                    self.send_resource(sample.body, sample.media_type, head_only)
                else:
                    media_type = "text/plain" if kind == "masked-text.epub" else "application/octet-stream"
                    page = '<!-- response -->\n<!doctype html><html><head><title>Harbor Gate</title></head><body>Sign in to read</body></html>'
                    self.send_resource(page.encode("utf-8-sig"), media_type, head_only)
                return True
            if kind == "swap.epub":
                sample = downloads["/books/harbor-notes.epub"]
                body = rich_footnote_epub() if token in recovered else sample.body
                self.send_resource(body, sample.media_type, head_only)
                return True
            if kind == "empty.epub":
                sample = downloads["/books/harbor-notes.epub"]
                self.send_resource(sample.body if token in recovered else b"", sample.media_type, head_only)
                return True
            if kind == "resumable-complete.epub":
                self.send_resource(large_epub.body, large_epub.media_type, head_only)
                return True
            if kind in ("resumable-large.epub", "resumable-changed.epub", "resumable-paused.epub", "resumable-invalid.epub"):
                self.serve_resumable(large_epub, head_only, prefix=128 * 1024,
                                     change_etag=kind == "resumable-changed.epub",
                                     delay=30 if kind == "resumable-paused.epub" else 0.5,
                                     invalid_range=kind == "resumable-invalid.epub")
                return True
            if kind not in ("interrupted.epub", "oversized.epub", "delayed-oversized.epub", "delayed.epub", "chunked.epub", "resumable.epub"):
                return False
            sample = downloads["/books/harbor-notes.epub"]
            if kind == "resumable.epub":
                self.serve_resumable(sample, head_only)
                return True
            if kind == "chunked.epub":
                self.protocol_version = "HTTP/1.1"
                self.send_response(200)
                self.send_header("Content-Type", sample.media_type)
                self.send_header("Transfer-Encoding", "chunked")
                self.send_header("Connection", "close")
                self.end_headers()
                self.close_connection = True
                if not head_only:
                    self.wfile.write(f"{len(sample.body):x}\r\n".encode("ascii") + sample.body + b"\r\n")
                    self.wfile.flush()
                    time.sleep(5)
                    try:
                        self.wfile.write(b"0\r\n\r\n")
                    except BrokenPipeError:
                        pass
                return True
            if kind == "interrupted.epub" and token in recovered:
                self.send_resource(sample.body, sample.media_type, head_only)
                return True
            if kind in ("delayed-oversized.epub", "delayed.epub"):
                # Give the device time to leave the Activity before the response headers arrive.
                time.sleep(10)
            if kind == "delayed.epub":
                self.send_resource(sample.body, sample.media_type, head_only)
                return True
            oversized = kind in ("oversized.epub", "delayed-oversized.epub")
            size = 513 * 1024 * 1024 if oversized else len(sample.body)
            self.send_response(200)
            self.send_header("Content-Type", sample.media_type)
            self.send_header("Content-Length", str(size))
            self.send_header("Connection", "close")
            self.end_headers()
            if not head_only:
                self.wfile.write(sample.body[:128])
                self.wfile.flush()
                if oversized:
                    # Keep the response open so the test can distinguish cancellation from an early EOF.
                    time.sleep(5)
            self.close_connection = True
            return True

        def serve_resource(self, head_only):
            path = urlsplit(self.path).path
            if download_faults and self.serve_fault(path, head_only):
                return
            if path == "/":
                self.send_response(302)
                self.send_header("Location", "/feed.xml")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if path == "/feed.xml":
                if self.headers.get("If-None-Match") == feed_etag:
                    self.send_response(304)
                    self.send_header("ETag", feed_etag)
                    self.end_headers()
                    return
                self.send_resource(feed, "application/rss+xml; charset=utf-8", head_only, etag=feed_etag)
                return
            download = downloads.get(path)
            if download is None:
                self.send_error(404)
                return
            self.send_resource(download.body, download.media_type, head_only, filename=download.filename)

        def send_resource(self, body, media_type, head_only, *, etag=None, filename=None):
            self.send_response(200)
            self.send_header("Content-Type", media_type)
            self.send_header("Content-Length", str(len(body)))
            if etag:
                self.send_header("ETag", etag)
            if filename:
                self.send_header("Content-Disposition", "attachment; filename*=UTF-8''" + quote(filename, safe=""))
            self.end_headers()
            if not head_only:
                self.wfile.write(body)

    return FormatFeedHandler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--download-faults", action="store_true", help="Enable loopback download failure fixtures.")
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")
    directory = args.output.resolve()
    origin = f"http://{HOST}:{args.port}"
    feed, downloads = prepare(directory, origin)
    if args.prepare_only:
        print(f"Prepared {len(downloads)} downloads in {directory / 'feed.xml'}", flush=True)
        return
    with ThreadingHTTPServer((HOST, args.port), handler_for(feed, downloads, args.download_faults)) as server:
        print(f"{origin}/feed.xml — {len(downloads)} downloads", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
