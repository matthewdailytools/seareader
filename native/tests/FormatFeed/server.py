"""Serve an RSS 2.0 fixture catalog and its actual book files on loopback."""

import argparse
import hashlib
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote, urlsplit
from xml.etree import ElementTree as ET

from fixtures import generate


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


def handler_for(feed, downloads):
    feed_etag = '"' + hashlib.sha256(feed).hexdigest() + '"'

    class FormatFeedHandler(BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.serve_resource(head_only=True)

        def do_GET(self):
            self.serve_resource(head_only=False)

        def serve_resource(self, head_only):
            path = urlsplit(self.path).path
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
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")
    directory = args.output.resolve()
    origin = f"http://{HOST}:{args.port}"
    feed, downloads = prepare(directory, origin)
    if args.prepare_only:
        print(f"Prepared {len(downloads)} downloads in {directory / 'feed.xml'}", flush=True)
        return
    with ThreadingHTTPServer((HOST, args.port), handler_for(feed, downloads)) as server:
        print(f"{origin}/feed.xml — {len(downloads)} downloads", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
