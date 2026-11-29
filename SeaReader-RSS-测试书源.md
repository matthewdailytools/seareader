# SeaReader 电子书测试 RSS

本机订阅地址为 `http://127.0.0.1:17831/feed.xml`。下载内容包含 TXT、EPUB、PDF、FB2、FB2.ZIP、HTML、XHTML、DOCX、ODT、CBZ、MOBI、AZW 和 AZW3 共 13 个样本。Kindle 样本固定来源版本和 SHA-256。 [RSS 2.0 规范](https://www.rssboard.org/rss-specification) · [Kindle 样本来源](https://github.com/bfabiszewski/libmobi/tree/85dcfe803fc2a21020ddcf15c3eb66b93d388add/tests)

## 频道与条目

使用 UTF-8 XML 和 `<rss version="2.0">`。频道包含 `title`、`link` 和 `description`。每个 `<item>` 表示一个可以独立下载的电子书附件。

| 字段 | 要求 | 含义 |
| --- | --- | --- |
| `link` | 必填 | 可以直接 GET 下载电子书的绝对 HTTP 或 HTTPS 地址 |
| `enclosure` | 必填 | `url` 与 `link` 一致，`length` 是实际字节数，`type` 是 MIME 类型 |
| `guid` | 必填 | 稳定的条目唯一值，测试源采用 `isPermaLink="false"` |
| `title` | 建议 | 提供时用作入库书名。缺失或为空时，取下载链接中解码后的文件名，去掉格式后缀 |
| `description` | 可选 | 样本说明。省略 `title` 时需提供，以满足 RSS 2.0 的条目要求 |

书名回退会去掉 `.fb2.zip` 的复合后缀。例如 `harbor-notes.xhtml` 的入库名是 `harbor-notes`。下载保留文件名。同一文件内容重复导入时，保留首次入库的名称。

## 无名称条目示例

```xml
<item>
  <description>XHTML 电子书下载样本</description>
  <link>http://127.0.0.1:17831/books/harbor-notes.xhtml</link>
  <guid isPermaLink="false">urn:seareader:format-test:harbor-notes.xhtml</guid>
  <enclosure url="http://127.0.0.1:17831/books/harbor-notes.xhtml"
             length="1361" type="application/xhtml+xml"/>
</item>
```

## 运行

在项目根目录运行下面的命令，然后在 SeaReader 的订阅窗口添加上述地址。服务使用本机回环地址。首次生成会下载并核验三个 Kindle 样本。生成的 XML 和书籍保存在 `release/format-test-feed`。

```powershell
python -B native/tests/FormatFeed/server.py
```

该命令在前台运行时可按 Ctrl+C 停止。端口可通过 `--port` 指定，RSS 中的下载链接会随端口变化。

## 验收

已核对 13 条直链的 HTTP 响应、实际字节数、MIME 类型及内容哈希。使用 Windows 原生版的订阅、下载队列与入库路径导入全部 13 个文件，验证了来源标题、XHTML 文件名回退、FB2.ZIP 文件名保留和重复任务复用。
