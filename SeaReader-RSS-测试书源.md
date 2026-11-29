# SeaReader 电子书测试 RSS

本机订阅地址为 `http://127.0.0.1:17832/feed.xml`。测试书源包含 TXT、EPUB、PDF、FB2、FB2.ZIP、HTML、XHTML、DOCX、ODT、CBZ、MOBI、AZW、AZW3 和 AZW4 共 14 个样本。前三个 Kindle 样本固定来源版本和 SHA-256，AZW4 样本内嵌两页自制 PDF。内测版 `.220` 可继续使用 `http://127.0.0.1:17831/feed.xml` 的 13 项测试书源。 [RSS 2.0 规范](https://www.rssboard.org/rss-specification) · [Kindle 样本来源](https://github.com/bfabiszewski/libmobi/tree/85dcfe803fc2a21020ddcf15c3eb66b93d388add/tests)

## 频道与条目

使用 UTF-8 XML 和 `<rss version="2.0">`。频道包含 `title`、`link` 和 `description`。每个 `<item>` 表示一个可以独立下载的电子书附件。

| 字段 | 要求 | 含义 |
| --- | --- | --- |
| `link` | 必填 | 可以直接 GET 下载电子书的绝对 HTTP 或 HTTPS 地址 |
| `enclosure` | 必填 | `url` 与 `link` 一致，`length` 是实际字节数，`type` 是 MIME 类型 |
| `guid` | 必填 | 稳定的条目唯一值，测试源采用 `isPermaLink="false"` |
| `title` | 建议 | 去除首尾空白后用作入库书名。缺失、为空或只有空白时，取下载链接中解码后的文件名，去掉格式后缀 |
| `description` | 条件必填 | 没有有效的 `title` 时请提供电子书说明 |

书名回退会去掉 `.fb2.zip` 的复合后缀。例如 `harbor-notes.xhtml` 的入库名是 `harbor-notes`。下载保留文件名。同一文件内容重复导入时，保留首次入库的名称。

## 无名称条目示例

```xml
<item>
  <description>XHTML 电子书下载样本</description>
  <link>http://127.0.0.1:17832/books/harbor-notes.xhtml</link>
  <guid isPermaLink="false">urn:seareader:format-test:harbor-notes.xhtml</guid>
  <enclosure url="http://127.0.0.1:17832/books/harbor-notes.xhtml"
             length="1361" type="application/xhtml+xml"/>
</item>
```

## 运行

在项目根目录运行下面的命令，然后在 SeaReader 的订阅窗口添加上述地址。服务使用本机回环地址。首次生成会下载并核验三个 Kindle 样本。生成的 XML 和书籍保存在 `release/format-test-feed-221`。

```powershell
python -B native/tests/FormatFeed/server.py --port 17832 --output release/format-test-feed-221
```

该命令在前台运行时可按 Ctrl+C 停止。端口可通过 `--port` 指定，RSS 中的下载链接会随端口变化。

## 验收

已核对 14 条直链的 HEAD 和 GET 响应、实际字节数、MIME 类型及内容哈希。Windows 原生版通过实际订阅、下载和入库流程导入全部 14 项。省略 `title` 和仅含空白两种情况下，`harbor-notes.xhtml` 的书库名称均为 `harbor-notes`。有效标题、FB2.ZIP 原文件名、重复下载任务复用和 AZW4 内嵌 PDF 的字节一致性也已验证。
