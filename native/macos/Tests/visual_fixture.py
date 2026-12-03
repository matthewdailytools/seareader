"""Create the synthetic visual library under a NEW disposable home."""

import argparse
import datetime
import hashlib
import json
from pathlib import Path
import sqlite3
import time
import uuid


STORY = """渡船到岸的时候，天刚刚亮。石阶上有一层薄薄的盐霜。阿宁提着行李，沿着防波堤走向灯塔，听见身后有人叫她的名字。
是邮差老林。他从帆布袋里取出一封信，信封上画着一只展翅的燕鸥。邮戳已经模糊，收信人的地址倒还清楚，写的是十年前就搬走的那家书店。
「我想，你也许知道该把它交给谁。」老林说。
阿宁没有拆信。她记得书店后院那扇蓝色木门，也记得每逢涨潮，窗台上的玻璃瓶便会映出细碎的金光。那年夏天，她和哥哥在那里画完了第一张海图。
从码头到旧街只隔着一座小桥。卖花的人正在桥头摆摊，水桶里斜插着几枝白色的桔梗。她买了一枝，把它夹在行李袋的搭扣下。
街角的钟敲了七下。面包铺推开窗子，热气涌出来，带着烤麦子的香味。她循着熟悉的路往前走，在一面爬满常春藤的墙前停了下来。
蓝门还在。门上的铜铃换成了一串白色贝壳，风一吹，声音很轻。门缝里露出一点暖黄的灯光。
她敲了两下。屋里传来挪动椅子的声音。一个戴眼镜的年轻人探出头来，看了一眼她手中的信，便侧过身让她进去。
书架一直排到天花板。靠窗的长桌上铺着一张旧海图，纸边用四块圆石压着。阿宁认出了自己的笔迹。浅滩旁边那行小字，标的是退潮后可以步行通过的时间。
「这张图是昨天送来的。」年轻人说，「送图的人说，等第一班船到了，就有人来取。」
阿宁把花放进窗边的瓶子里，坐下来拆开了信。里面只有一张对折的纸和一把小小的铜钥匙。纸上写着一个日期，正是今天。
窗外，晨雾渐渐散开。远处一艘白帆船绕过礁石，驶向海湾深处。她把钥匙握在掌心，忽然想起灯塔底下那只生了锈的铁箱。
她翻到海图背面。纸上多了几道新画的铅笔线，从旧书店出发，经过桥头和码头，最后停在灯塔西侧。那里原本是一片空白。
年轻人递给她一支铅笔。她在空白处慢慢画下一只小船，又在船旁写下潮水退去的时刻。"""

BOOKS = [
    ("海岸来信", "林听海", "txt"),
    ("岛屿纪事", "沈岚", "txt"),
    ("沿河而行", "江岚", "txt"),
    ("夏日花园", "季安", "epub"),
    ("雾中的灯塔", "顾川", "txt"),
    ("远山笔记", "简宁", "txt"),
    ("从春天到冬天的海岸植物观察手册", "许知行", "txt"),
    ("港湾测绘", "陈知潮", "pdf"),
]


def cover(data):
    value = 2166136261
    for char in hashlib.sha256(data).hexdigest():
        value = ((value ^ ord(char)) * 16777619) & 0xffffffff
    return value % 6


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("home", type=Path)
    parser.add_argument("--four-reading", action="store_true",
                        help="Seed four active books to exercise the home limit and full list")
    args = parser.parse_args()
    originals = {ext: (args.fixtures / f"harbor-notes.{ext}").read_bytes()
                 for ext in ("epub", "pdf")}
    args.home.mkdir(parents=True, exist_ok=False)
    library = args.home / "Library/Application Support/SeaReader"
    books = library / "Books"
    books.mkdir(parents=True)
    db = sqlite3.connect(library / "mac-library.sqlite")
    db.execute("CREATE TABLE records(namespace TEXT NOT NULL, key TEXT NOT NULL, "
               "payload BLOB NOT NULL, PRIMARY KEY(namespace,key))")

    def save(namespace, key, payload):
        db.execute("INSERT INTO records VALUES(?,?,?)",
                   (namespace, key, json.dumps(payload, ensure_ascii=False).encode()))

    # Foundation Date uses 2001-01-01 as its reference date.
    now = time.time() - 978307200
    used = set()
    manifest = []
    for index, (title, author, ext) in enumerate(BOOKS):
        if ext == "txt":
            text = title + "\n\n" + STORY
            if index == 0:
                text = "\n\n".join(name + "\n\n" + STORY for name in
                                   ("第一章  潮汐来信", "第二章  归航", "第三章  海图"))
            data = text.encode()
            if index and len(used) < 6:
                target = min(set(range(6)) - used)
                suffix = 0
                while cover(data) != target:
                    suffix += 1
                    data = (text + "\n\n附记 " + str(suffix)).encode()
            used.add(cover(data))
        else:
            data = originals[ext]
        digest = hashlib.sha256(data).hexdigest()
        ident = str(uuid.uuid5(uuid.NAMESPACE_URL, digest)).upper()
        filename = f"{ident}.{ext}"
        (books / filename).write_bytes(data)
        book = dict(id=ident, digest=digest, title=title, author=author,
                    originalName=f"{title}.{ext}", filename=filename, format=ext.upper(),
                    imported=now - 60 - index * 46000, status="未读", hiddenFromContinue=False)
        if index == 0:
            book.update(opened=now - 20, status="在读")
            save("reading", ident, dict(position=dict(chapter=0, offset=0), marks=[],
                                       recognizedPages={}, progressFraction=0,
                                       locationLabel="第一章  潮汐来信"))
        if args.four_reading and 0 < index < 4:
            book.update(opened=now - 20 - index * 3600, status="在读")
            save("reading", ident, dict(position=dict(chapter=0, offset=0), marks=[],
                                       recognizedPages={}, progressFraction=[0, 0.32, 0.68, 0.15][index],
                                       locationLabel=["", "第 2 页", "第 3 页", "第一章"][index]))
        if index == 4:
            book.update(finished=now - 3600, status="读完")
        save("books", ident, book)
        manifest.append(f"{digest}  {title}.{ext}")
    save("settings", "reading-seconds", {datetime.date.today().isoformat(): 180})
    db.commit()
    db.close()
    (args.home / "visual-samples.sha256").write_text("\n".join(manifest) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
