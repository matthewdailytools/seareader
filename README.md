# SeaReader 深海阅读器

适用于 Windows 11 x64 的桌面阅读器。支持离线阅读、查找、续读、书签和标注。书籍与阅读数据保存在本机。

## Windows 原生版

原生项目位于 `native/SeaReader.Native`，采用 C#、.NET 10 和 WPF。TXT 在后台解码和建立索引，阅读控件分段排版。控制栏默认隐藏。指针靠近书页上沿时显示目录、搜索和排版等工具，靠近下沿时显示进度。离开后临时工具会收起。点击正文中部、「显示工具」或按 `F` 可打开完整工具，按 `Esc` 可收起。字号、主题和阅读方式在对应按钮中调整。[Apple Books 阅读交互](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac) · [阅读菜单交互参考](https://help.kobo.com/hc/en-us/articles/360020494854-About-the-Kobo-eReader-Reading-Menu)

Windows 11 阅读窗口平时只显示书名和原生窗口按钮。指针移到顶部或按 `F6` 可唤出阅读工具，按 `F` 可同时显示顶部工具与底部进度。左侧的返回图标打开书库，目录和标注在旁边分组。右侧是排版、搜索、更多工具和独立的当前页书签。宽度不足时工具浮在书名下方，悬停截断的书名可看全名。搜索、排版和其他面板打开时，对应按钮会带有选中状态。工具显隐时，书名、正文与页码的位置保持稳定。标题栏随浅色、护眼或深色主题变化。[Apple Books 页顶工具参考](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac) · [Windows 原生标题栏](https://learn.microsoft.com/en-us/dotnet/api/system.windows.shell.windowchrome)

Windows 可执行文件和应用窗口共用 SeaReader 的薄荷绿书本图标。`native/build-app-icon.ps1` 从书库使用的书本图形生成 16 到 256 像素的多尺寸 ICO。

用 `Tab` 浏览标题栏时，按 `Enter` 打开面板，取消后焦点回到入口按钮。比如从标题栏打开搜索，按 `Esc` 后可直接按 `Tab` 进入排版。从正文按 `Ctrl+F` 打开搜索，取消或跳转到结果后都可继续阅读。[Apple 键盘交互指南](https://developer.apple.com/design/human-interface-guidelines/keyboards)

焦点在标题栏时，按 `Ctrl+F`、`Ctrl+T`、`Ctrl+Shift+D` 或 `Ctrl+Shift+N` 打开阅读面板，关闭后可继续操作之前聚焦的按钮。阅读可重排 EPUB 时，按 `Ctrl+Shift+G` 可直接查找书内术语。`Ctrl+O` 在书库打开导入选择器，沿用书库的导入偏好。在阅读窗口中，选中的书会打开到独立窗口。[Apple Books 键盘快捷键](https://support.apple.com/my-mm/guide/books/ibk0a716cf4-9a70-485b-9835-72e3c7ed6c29/mac)

在阅读窗口中，`F6` 依次聚焦正文、顶部阅读工具、已打开的阅读面板和底部进度，`Shift+F6` 反向切换。在每个区域内仍可用 `Tab` 操作各个控件。从搜索或笔记面板移开时会保留输入与原来的焦点位置。Aa、更多菜单、文本编码下拉框和跳页浮层沿用各自的键盘操作。[Windows 区域导航指南](https://learn.microsoft.com/en-gb/windows/apps/design/accessibility/keyboard-accessibility#keyboard-navigation-between-application-panes-with-f6)

阅读时按 `Ctrl+Shift+S` 或选择「更多 → 复习卡片」。卡片先显示已保存的高亮和笔记，再显示 EPUB 原书提供的术语和释义。按 `Enter` 翻面，按空格看下一张，按 `Esc` 回到刚才聚焦的位置。原文仍可定位的标注卡片提供「定位原文」，用页角的返回按钮即可回到之前的阅读位置。[Apple Books 复习卡片指南](https://support.apple.com/sr-rs/guide/books/ibks836b154c/8.0/mac/26)

指针停在阅读标题区或阅读工具上时，顶部工具保持可用。移回正文、移到右上角 Windows 窗口按钮或离开窗口时，临时唤出的工具会收起。正在使用浮层或工具上的键盘焦点时，工具保持展开。

阅读时按 `Ctrl+I` 或选择「更多 → 书籍信息」，可查看并选中完整书名。面板也显示格式和书中已有的作者信息。书名较长时可在面板内滚动，关闭后回到打开面板时的工具或正文。

书库和阅读器会使用 EPUB、PDF 文档属性、FB2（含 ZIP 容器）和 DOCX 文件中已有的书名与作者。缺少书名时显示文件名，缺少作者时收起作者行。书库在后台读取并缓存这些信息。

在书库的封面、列表或首页「继续阅读」中，可从单本书的「更多」查看同样的信息。用键盘聚焦书卡后，也可以按 `Ctrl+I`。关闭后回到原来的书卡或按钮，书库选中状态和阅读记录保持原样。[Apple Books 书籍详情入口](https://support.apple.com/en-us/guide/books/ibks5f526382/mac)

分页阅读时可用方向键翻页。PDF 和固定版 EPUB 当前页能完整纵向显示时，`↑/↓` 也可前后翻页。放大到需要纵向滚动时，这两个键用于滚动当前页。分章电子书支持 `Alt+←/→` 跳到相邻章节，`Alt+↑/↓` 跳到章首或章末。EPUB 按书籍目录中的主章节跳转，支持同一正文页上的不同章节位置和固定版式目录。章节中的子项仍可从完整目录打开。[Apple Books 翻页快捷键](https://support.apple.com/my-mm/guide/books/ibk0a716cf4-9a70-485b-9835-72e3c7ed6c29/mac)

阅读 TXT 小说时，点「目录」或按 `Ctrl+T` 可在本机自动识别章节。支持简繁中文、日文和英文的常见章节标题，识别卷与章的层次，并标出当前章节。选择条目可前往原文，跨位置跳转可用页角返回。`Alt+←/→` 跳相邻章节，`Alt+↑/↓` 跳到章首或章末。首次使用目录或章节快捷键才扫描全文。

TXT 中用 `## 第三章` 等 Markdown 写法标记的常见章标题，也可加入自动目录。导航中只显示标题文字，跳转会定位到原文所在行。

可重排 EPUB 会在纸面右下方显示本章余页。页数按作者目录中的实际章末计算，支持多章共用一个内容文件，以及一章跨多个文件。双页中已显示的本章页面计入阅读进度，窗口或字号改变时按新排版更新。未列入目录的封面不显示章余页，暂未排到章末时保留整书页码。[Apple Books 阅读页脚参考图](https://ipcdn-web.apple.com/assets/v2/web/167b37a1-b108-4396-baaa-5c479c01b108)

在书库的封面和列表视图中，按住 `Ctrl` 点击可逐本选择，按住 `Shift` 点击可选择连续范围。选中多本后，可从「加入收藏」、右键菜单或 `Shift+F10` 一次加入收藏。在宽窗口也可以把所选书卡一起拖到侧栏的自建收藏。已有成员照常保留，选择和浏览位置在操作后可继续使用。焦点在书目内时，按 `Esc` 可以清除多选。[Apple Books 自建收藏](https://support.apple.com/guide/books/create-custom-collections-ibkse71c34db/mac)

在侧栏或导航抽屉中，右击自建收藏或聚焦后按 `Shift+F10` 可重命名和删除。打开当前收藏时，也可从书目旁的「收藏管理」进入。管理另一收藏时可继续浏览当前书架。删除收藏后，书籍仍可从「全部书籍」访问。[Apple Books 收藏管理](https://support.apple.com/guide/books/create-custom-collections-ibkse71c34db/mac)

首页的「继续阅读」单行展示最近三本。窄窗可拖动横向滚动条或按住 `Shift` 滚动鼠标滚轮，按 `Tab` 聚焦书卡时会将它滚入视口。更多在读书籍可从「查看全部」或书库导航进入。封面和列表会显示已保存的阅读百分比或位置。TXT 和普通横排 EPUB 按原文位置计算，包含竖排的分页 EPUB 使用已测得的全书页码，PDF 按物理页计算。续读时恢复到已保存的原文位置。通过键盘移出当前书卡或将其标为已读完后，可从相邻书卡继续操作。[Apple Books 首页参考](https://support.apple.com/en-gb/guide/books/abd656cd9034/8.0/mac/26)

正常向前翻到末页，或在连续模式顺序滚动到书末，书籍会加入「已读完」，并计入当年的阅读目标。直接跳到末页、重新打开或调整排版时保留原有阅读状态。阅读器的「更多」可手动标记已读完或改为仍在阅读，书库的书卡菜单也能修改状态。修改状态时保留原文位置、书签和标注。[Apple Books 阅读状态](https://support.apple.com/en-kw/guide/books/ibks33867842/mac)

「已读完」默认按完成月份从新到旧分组，每本书显示完成日期。未保存日期的旧书目列在「未记录日期」中。可从书卡菜单选择「编辑完成日期…」，输入 `YYYY-MM-DD` 或用日历选择。保存后，书目归入对应月份，年度阅读目标按修改后的日期统计。此书架的排序单独保存。[Apple Books 已读完收藏](https://support.apple.com/en-kw/guide/books/ibks33867842/mac)

首页的「今日阅读」和「今年已读」可分别点「调整目标」，在卡片内设置分钟数或本数。按 `Enter` 保存，按 `Esc` 取消并回到原按钮。保存后立即按新目标计算进度，累计阅读时长和读完记录继续参与统计。完整的「阅读目标」页面在同一书库窗口内，可用标题旁的返回按钮回到书架。 [Apple Books 首页阅读目标](https://support.apple.com/en-lamr/guide/books/ibks7c41beea/mac)

在书库顶部的「设置」或窄窗「更多」里，可选择启动时打开书库或上次阅读，以及导入单个文件后返回书库或立即打开。默认进入书库，单文件和批量导入后留在书库。选择上次阅读时会打开最近仍在继续阅读中的一本，沿用它已保存的位置。Windows 的「打开方式」和文件启动参数会直接打开指定文件。点书架上的书打开阅读窗口后，返回书库会保留该书的选中位置。[Apple Books 首页与继续阅读](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac)

同一书库窗口内，切回首页、分类或自建收藏时，会恢复之前浏览的书卡、选中项和已展开的书目。窗口宽度改变封面列数时，可接着浏览原书卡。从书卡按 `Ctrl+F` 搜索，按 `Esc` 回到之前的书卡和键盘焦点。各书架分别保存封面或列表模式与排序，旧版偏好作为首次进入的默认值。[Apple Books 书库显示和排序](https://support.apple.com/en-euro/guide/books/ibks4b6d6f7a/mac)

窄窗口的书库导航可从标题旁的按钮展开。分类、收藏和订阅等入口集中在同一抽屉内，书目在原位显示。可用方向键浏览，按 `Enter` 确认，按 `Esc` 或点击抽屉外收起。宽窗口显示常驻导航。[Windows 自适应导航](https://learn.microsoft.com/en-us/windows/apps/design/controls/navigationview)

书库内容较窄时，搜索和导入仍在顶栏，可从「更多」使用 OCR 和调整设置。截断的收藏名可悬停或聚焦查看全名。在收藏内搜索时，顶栏保留收藏名，书目区域显示「搜索结果」。[Apple Books 收藏指南](https://support.apple.com/guide/books/create-custom-collections-ibkse71c34db/mac)

在分页模式下，触控板斜滑按主方向翻页，同一次滑动只翻一次。放大后的 PDF 可先纵向滚动当前页，连续模式下可在放大的 PDF 内左右平移。

分页阅读时，可在「Aa 排版」或固定版式 EPUB 的「视图」中选择纸页翻动、快速淡入或无动效。选项也可从「更多」打开。短横滑松手会回到原页，翻页期间页码仍由当前阅读位置更新。动效遵循 Windows 的动画设置。[Apple Books 翻页方式参考](https://support.apple.com/guide/ipad/read-books-ipadc8494b6b/26/ipados/26)

竖排 EPUB 分页时，纸页动效使用书内已渲染的正文，并沿原书的翻阅方向展开。由双页到居中末页时用快速淡入过渡。页码独立更新，浮动工具按原有方式显示。快速连翻时，正文画面未及时就绪会直接换页。

在「排版」或「视图」中选择「两侧页边均前进」后，可点击或轻触任一页边，按书籍顺序翻到下一页。方向键、滑动和底部的上一页按钮仍可后退。这一选项默认关闭，开启后应用于所有阅读窗口，连续滚动时隐藏。[Apple Books 两侧页边设置](https://support.apple.com/en-au/guide/iphone/iphc1af7c57/ios)

在「Aa 排版」里可以切换左右翻页与上下滚动，PDF 和固定版式 EPUB 使用「视图」。浮层在按钮下展开，短窗口可滚动查看全部设置。切换后可在原浮层继续调整。左右翻页可选择自动、单页或双页。自动模式下，双页的单叶高度达到单页模式的 97% 且当前字号有足够的正文空间时展开，缩窄至低于 95% 或正文空间不足时恢复单页。这样在窗口宽度临界点来回调整时，纸面尺寸变化更小。宽而较矮的窗口也能在正文空间足够时展开。手选双页可在更窄的窗口展开。横排按可用行宽和行数判断，竖排按可用栏高和栏数判断。调整窗口和字号后，正文跟随原文位置重排。[Apple Books 窗口和阅读布局](https://support.apple.com/sr-rs/guide/books/ibks8923126d/8.0/mac/26)

「经典」「舒展」「醒目」各自保存字体、行距、词距、页边距、粗体和对齐设置。在「更多外观」里调整后，所选预设会显示「已自定义」。切回同一预设会恢复这些设置。可用「恢复此预设默认」还原当前预设，字号、背景、英文断字和单双页可独立调整。旧版阅读设置会沿用，曾保存的旧版自定义排版也可从「恢复自定义」取回。[Apple Books 排版自定与重设](https://support.apple.com/en-ca/guide/books/ibks8923126d/mac)

可重排正文的词距可调至字体默认空格宽度的 80% 到 160%。只调整原有的普通词间空格，并按新宽度重新分页。两端对齐会继续按行宽分配空白。[Apple Books 词距参考](https://support.apple.com/en-euro/guide/ipad/ipadc8494b6b/27/ipados/27)

竖排 EPUB 的字体、粗体、栏距、词距和对齐同样在「Aa 排版」中调整。默认的「原书字体」「原书对齐」沿用书内样式，默认栏距也沿用原书。调整时，双页中的两张纸页使用同一排版设置并重新计算章内页码。设置为默认后，正文恢复书内的排版，注音和竖排中的横排数字继续显示。[Apple Books 竖排样式](https://help.apple.com/itc/booksassetguide/en.lproj/itc7e9ec52f7.html)

在「更多外观 → 逐行辅助」选淡化强度后，可用鼠标或触屏拖动当前行旁的拖柄，在当前纸页的可见行间移动。也可以点击正文选择一行，在正文或拖柄获得焦点后按 `↑`、`↓` 逐行阅读。分页中点带上下箭头的页边可移到上一行或下一行，读到一页末行可接着读下一页。左右滑动仍可整页翻动。调整字号与窗口时，引导线随原文位置重新定位。[Apple Books 逐行辅助](https://support.apple.com/en-euro/guide/ipad/ipadc8494b6b/27/ipados/27)

「排版」首屏可调整字号、背景、阅读方式和页面布局。「视图」把 PDF 和固定版式书籍的显示方式放在首行。选项、下拉列表、滑块和滚动条会随阅读背景调整颜色。使用 Windows 对比度主题时，文字和选中控件使用系统颜色。用 `Tab` 在控件间移动焦点，在下拉框上按 `F4` 展开列表，再用方向键和 `Enter` 选择。`Esc` 会先收起下拉列表，再关闭浮层。[Microsoft Windows 对比度配色](https://learn.microsoft.com/en-us/windows/apps/design/accessibility/high-contrast-themes)

展开「排版」或「视图」中的「更多外观」，可以把书页亮度调至 70%–100%。亮度应用于正文、插图和原稿页，工具栏和窗口外围沿用当前主题。亮度会保存。Windows 对比度主题启用期间使用完整亮度，关闭后恢复偏好。[Apple Books 阅读菜单参考](https://support.apple.com/guide/iphone/read-books-iphc1af7c57/ios)

TXT 和可重排电子书采用 2∶3 的单页宽高比，双页展开为 4∶3，接缝处纸面连续。常规页的默认外侧留白约为单叶宽度的 12.6%，双页内侧各约 6.75%。窄单页两侧留白随页幅平滑收至约 10%，给正文多留一些宽度。正文从纸面高度约 10.2% 处起排，页底留出至少 13% 给页码和空白，正文区按完整行收尾。横向留白可在排版中调节，点击底部页码可跳页。工具和章节状态浮在阅读区边缘，显隐时书页尺寸一致。页形和常规留白参考 Mac 双页截图，窄单页留白参考 iPad 竖屏单栏图，自动切换阈值为 SeaReader 的实现。PDF 和固定版式 EPUB 按各自的原稿页幅显示。[Mac 双页图](https://help.apple.com/assets/67DB47E269E8D943E20D7C8C/67DB47E569E8D943E20D7C92/en_GB/dd59d48bbbfe90b45c47d9b0b093f102.png) · [iPad 单页图](https://help.apple.com/assets/698A8EFC4AF0A5C4CF042598/698A8F004AF0A5C4CF04259E/en_US/30823d2ec776d6dbd5f2683f6e934393.png)

双页阅读时，后台正在排版首组双页，或没有位置声明的末尾只剩一页，已可读的一页会居中显示。该页沿用展开时的单页尺寸和正文行宽，横向留白对称。翻到不同页幅时用淡入淡出衔接。

可重排 EPUB 的双页会按书内声明放置指定的左页、右页和居中页。需要补齐跨页时，空白一侧不计入页码。书内指定只显示单页的章节会单独排版，指定仅横向展开的章节会随阅读窗口宽高调整。翻页、跳页和续读使用实际正文位置。[EPUB 双页位置声明](https://www.w3.org/TR/epub-rs-33/#page-spread)

分页 EPUB 的翻页方向跟随书籍明确指定的装订方向。同一本书由横排进入竖排时，文字仍按原书字向排布，左右键和横滑方向沿用整本书的装订顺序。作者指定竖排章节从某一侧开始时，双页会把首叶放在该侧。对面需要补出的空白纸面仍可翻页。[EPUB 分页顺序](https://www.w3.org/TR/epub-33/#attrdef-spine-page-progression-direction)

TXT 文件末尾的换行用于结束最后一行，书中实际空行与原文位置保留。旧版阅读记录落在文件末尾时，会恢复到新排版对应的末页。

可重排 EPUB 的自动段间留白在同页段落之间显示。分页落在这类留白时，下一页从接下来的正文起排。若旧版续读点保存于这个空行，新版会打开对应的正文页。分页页码和辅助技术读取的可见正文从实际页首开始。

首次打开可重排 EPUB 时，优先进入书中标明的阅读起点。书籍只标明了前言、正文等地标时，按书籍顺序从最早的有效地标开始。封面和之前的页面仍可翻回，整书页码从首页计算。再次打开时从保存的阅读位置继续。[Apple Books 导航文档](https://help.apple.com/itc/booksassetguide/en.lproj/itc0f175a5b9.html)

可重排 EPUB 的原书标题按 `<h1>` 到 `<h6>` 分层排版，并随阅读字号一起缩放。原书以标题开章时直接显示该标题，章首从普通正文开始时补充章名。[Apple Books 内容结构指南](https://help.apple.com/itc/booksassetguide/en.lproj/itc8b763f645.html)

PDF 可在「视图」选「适合双页」。两张相邻物理页保持各自原始宽高比，用同一比例缩放。窄窗和矮窗的左右翻页模式使用单页，切换时保留当前物理页。双页末尾只剩一页时沿用双页的缩放方式，并将该页居中显示。PDF 和固定版式 EPUB 在适合单页或双页时会利用当前窗口的宽度，横向原稿也按整页适配。点击任一页可把它设为当前页，选字、标注、书签和 OCR 均按实际页码处理。显示方式会保存供后续阅读窗口使用。[Apple 预览显示模式](https://support.apple.com/en-mide/guide/preview/prvw11470/mac)

PDF 和固定版式 EPUB 在「视图」选「上下滚动」后，相邻原稿页会纵向连续排列。滚轮、触屏拖动和键盘可直接跨过页缝，`Page Up` 和 `Page Down` 按视口滚动。固定版式 EPUB 的页边直接相接，PDF 页之间有少量留白。跳转或返回后，续读记录按最终显示的页和页内位置更新。重新打开书籍或调整窗口时会恢复页内位置。[Apple Books 固定版式连续滚动](https://help.apple.com/itc/booksassetguide/en.lproj/itc56959c420.html)

横排正文的可重排 EPUB、FB2、HTML 和 DOCX 在「Aa 排版」选择「上下滚动」后，会在同一视口接续显示前章末尾和下一章开头。滚轮、触屏拖动和键盘可以一次跨过章界，`Page Up` 和 `Page Down` 留一行重叠。选中文字可跨章复制或翻译，单个高亮或笔记保存在同一章的原文位置。切换阅读方式或调整窗口时，会保留原文位置。[Apple Books 流式书籍滚动](https://help.apple.com/itc/booksassetguide/en.lproj/itccf6b30e09.html)

可重排 EPUB 声明阅读方式时，「Aa 排版」提供「按书籍」。书籍可以为全书或个别章节指定分页、逐章滚动或连续滚动。连续章节可同屏接续，逐章滚动到边界后可用下一次滚动或翻页进入相邻章。也可手动选择「左右翻页」或「上下滚动」。导出的阅读数据包含此项 EPUB 偏好，恢复时已有的本机设置优先。[EPUB 阅读方式声明](https://www.w3.org/TR/epub-rs-33/#flow)

全书采用固定版式的 EPUB 可按原页读 XHTML 和 SVG。显示宽高、居中封面、左右页及阅读方向取自书籍声明，跨页原稿无缝拼合。窄窗自动采用单页，可按目录、页码或查找结果跳转。页面绘制使用 Windows 上的 Microsoft Edge WebView2 运行时，书内资源从 EPUB 读取，页面脚本和外部资源被禁用。混合版式 EPUB 采用文字重排。[EPUB 阅读系统固定版式规范](https://www.w3.org/TR/epub-rs-33/#sec-fixed-layouts)

固定版式页上的 XHTML 和 SVG 文本可直接选取、复制、高亮和添加笔记。书内查找会标出匹配的文字。切换单双页或调整窗口后，已保存的标注仍附在原稿文字上。纯图页可用 OCR 识别。

固定版式 EPUB 主阅读顺序中的文字和图片链接可用鼠标，或按 Tab 移到链接后按 Enter 打开。链接和目录都可定位到书内的元素锚点。用页角返回时会恢复来源书页及横纵滚动位置。[Apple Books 阅读导航](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac)

横排、竖排和固定版式 EPUB 都可在脚注标记旁打开可选字、可复制的浮层，支持独立的书内脚注文档。XHTML 脚注会保留明确设置的左右文字方向、粗体和斜体。旧式 HTML 脚注以纯文本显示。按 `Esc` 关闭浮层会回到原标记，保留书页和滚动位置。竖排和固定版式中，用 `<aside epub:type="footnote">` 标记的脚注正文在原页隐藏，写在普通段落里的注释仍参与排版。[Apple Books 脚注制作指南](https://help.apple.com/itc/booksassetguide/en.lproj/itccf8ecf5c8.html)

独立阅读窗口按书保存尺寸、位置和最大化状态。再次打开时，窗口会按显示缩放和可用工作区恢复。离开全屏时会恢复原来的窗口，直接在全屏中关闭也会沿用全屏前的尺寸。

按 `F11` 或从「更多」切换全屏。全屏时，把指针移到屏幕顶部或按 `F6` 可唤出「退出全屏」。`Esc` 先关闭正在使用的弹层或面板，下一次按下退出全屏。全屏期间继续阅读后，退出时会保留新的阅读位置。按 `Ctrl+W` 或用「更多 → 关闭阅读窗口」会保存进度并关闭当前阅读窗口。其他打开的书和书库可继续使用。

`Ctrl+T` 打开电子书目录，PDF 用此键打开页码输入。分页阅读时，按 `Ctrl+Shift+T` 打开页码和缩略图，再用方向键和 `Enter` 跳转。触屏上也可用双指从纸面向内捏合，松开两指后打开缩略图，选中页面再跳转。TXT、可重排电子书和固定版式 EPUB 也可从「更多」打开。可重排正文的缩略图按当前字号、纸页和主题从已排好的页生成，后台继续确认页数时可浏览已出现的缩略图。PDF 和固定版式 EPUB 的预览使用原稿页。[Apple Books 快捷键和手势参考](https://support.apple.com/my-mm/guide/books/ibk0a716cf4-9a70-485b-9835-72e3c7ed6c29/mac)

章节目录和页面导航都提供「固定」「分离」和关闭。固定后停在阅读窗口左侧。分离后可将导航窗口移到一旁并继续操作正文，或用「收回」返回阅读窗口。每本打开的书管理自己的导航，独立导航随所属阅读窗口关闭。

分离窗口优先打开在阅读窗口旁边。两侧空间不足时，导航贴屏幕工作区左边缘打开。

分离导航仍参与阅读窗口的键盘焦点循环。阅读窗口内按 `F6` 前进，按 `Shift+F6` 反向切换。从分离导航按任一组合键可直接返回正文。
分离窗口获得焦点时，`Ctrl+T` 和 `Ctrl+Shift+T` 可切换到可用的目录或页码导航。再次按当前面板的快捷键会关闭分离窗口。

拖动固定导航与正文之间的分隔线可调整宽度，也可聚焦分隔线后按左右方向键。每本书会记住自己固定的目录或页导航及宽度，从首屏起按保存的宽度排版。关闭面板或取消固定后，重开时回到未固定状态。

打开 PDF 后即可按 `Ctrl+T`。如果目录仍在后台读取，面板会显示进度提示。读取完成后，仍在使用面板时即可查看目录或前往页码。按 `Esc` 可关闭正在等待的面板。

带原书目录的 PDF 和固定版式 EPUB，可用导航面板标题下的「缩略图」和「目录」来回切换。固定在左侧时沿用当前宽度，分离后在同一个导航窗口内切换。正文保持原来的阅读位置，切回缩略图时可继续编辑尚未提交的页码。

分页 TXT 和可重排电子书同时提供目录与页面导航时，也可在同一面板内切换。在同一跳页范围内切回页面导航时，保留尚未提交的页码。连续阅读时可继续使用目录定位。

含内置目录的 PDF 会保留作者设置的章节层级。点「目录」或按 `Ctrl+T` 可定位到原稿页及适用的页内位置。页首显示当前主章节，进度区显示章数。`Ctrl+Shift+T` 或「更多 → 页码和缩略图」可继续按物理页定位。没有可用目录的 PDF 仍可用 `Ctrl+T` 打开页码导航。 [Apple Preview PDF 导航](https://support.apple.com/en-mide/guide/preview/prvw11470/mac) · [PDF 书签与目标](https://opensource.adobe.com/dc-acrobat-sdk-docs/library/pdfmark/pdfmark_Basic.html)

支持原始双指手势的 Windows 11 精确式触控板也能打开缩略图。开启系统「捏合缩放」时，将指针放在书页上，在触控板上用两指向内收拢后松开。平移和滚动由 Windows 按系统设置处理。[Windows 精确式触控板手势](https://learn.microsoft.com/en-us/windows/win32/input-precisiontouchpad/registertouchpadcapable)

从搜索、目录或页码连续跳转时，书页左下角保留最初阅读位置。可点击左下角或按 `Alt+Page Up` 回到原处，点击右下角或按 `Alt+Page Down` 回到刚才查看的位置。控制栏收起时也可往返。顺序翻页抵达返回目标时，页角按钮会收起。目录仍在定位时，关闭目录或切换到搜索会取消该次跳转。[Apple Books 阅读定位参考](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac)

按住底部进度条拖动时，页码、章节或原文提示会跟随滑块。停在已确认的分页或原稿页上会显示书页缩略图，松开前往，按 `Esc` 取消。只有一章的可重排电子书可先拖动到已排好的页，整书页数仍在计算时以省略号显示。长 TXT 在全书分页前仍可按原文进度跳转，分章书籍仍可先跳到其他章。页角返回按钮会避开浮动进度栏。[Apple Books iPad 底部拖动参考](https://support.apple.com/en-is/guide/ipad/ipadc8494b6b/ipados)

普通窗口和全屏的书名居中显示。指针停在有省略号的书名上，可看到完整名称。「标注与笔记」也可从「更多」或 `Ctrl+Shift+N` 打开，常用的目录、搜索、排版和书签留在顶部。[Apple Books 阅读工具](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac) · [Apple 工具栏设计指南](https://developer.apple.com/design/human-interface-guidelines/toolbars)

点击页码或按 `Ctrl+G` 会在页脚附近打开跳页浮层，阅读工具栏保持打开前的状态。分页 TXT 和可重排电子书的页码始终留在纸页中央的页脚，浮动进度条会根据空间放在页码上方或下方。输入页码后按 `Enter`，按 `Esc` 或点击浮层外可取消。调整窗口触发重新分页时，已输入的页码和编辑焦点会保留。长 TXT 和分章电子书在后台计算总页数时，可在跳页浮层或书内数字搜索中前往已排好的页。单页可继续按可见正文向前读，双页会在下一组页排好后执行等待的翻页。全书排版完成后会显示总页数。

EPUB 含有原书页码表时，点击页码或按 `Ctrl+G`，再选择「原书页码」。可按原标签查找，包括罗马数字和文字。重名条目列出各自章节，可用方向键选择后按 `Enter`。跳转后可用页角箭头返回，页脚继续显示当前阅读布局的页码。固定版式 EPUB 也可按原标签跳至原稿页。[Apple Books 页面映射](https://help.apple.com/itc/booksassetguide/en.lproj/itc0f175a5b9.html) · [EPUB 页码表](https://www.w3.org/TR/epub-33/#sec-nav-pagelist)

书内查找会逐章显示分章电子书的文字结果，并逐页显示 PDF 的文字和 OCR 匹配。含原书页码表的 EPUB 也可直接输入原书标签，例如 `iv` 或 `附 A–2`。相同标签会显示各自的章节位置。数字查询可以同时看到排版或原稿页码、原书页码和正文匹配。选中结果阅读时，剩余内容会继续查找。重新打开查找可以查看后续结果。[Apple Books 查找方式](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac) · [EPUB 原书页码表](https://www.w3.org/TR/epub-33/#sec-nav-pagelist)

阅读时点页顶「书签」或按 `Ctrl+D` 添加或取消当前页书签。点旁边的列表图标可查看本书书签，列表浮在按钮下方，按 `Esc` 关闭后焦点回到该按钮。`Ctrl+Shift+D` 和「更多 → 书签列表」也可打开列表。字号或单双页布局变化后，当前页仍能识别落在本页的原书签。列表显示对应的原文片段和当前排版的页码，PDF 显示原始页码。可重排正文支持 `Ctrl++` 和 `Ctrl+−` 调整字号，`Ctrl+0` 恢复默认字号。[Apple Books 书签操作](https://support.apple.com/en-gb/guide/books/ibks5f526382/8.0/mac/26) · [Apple Books 快捷键参考](https://support.apple.com/en-asia/guide/books/ibk0a716cf4-9a70-485b-9835-72e3c7ed6c29/mac)

书签跳转会等待目标页就绪，再关闭列表并记录页角返回位置。定位期间按 `Esc`、切换阅读工具或选中另一条书签，可以取消这次跳转并保留正在读的页面和续读位置。

在「Aa 排版」右击字号按钮或滑块可选择「恢复默认字号」。也可聚焦字号控件后按 `Shift+F10` 打开菜单。字号恢复为 18 DIP，随后可在同一个浮层继续调整排版。 [Apple Books 字号菜单](https://support.apple.com/en-tj/guide/books/ibks8923126d/mac)

EPUB 声明从右向左翻页时，双页从右页读起，点左页边缘或按左方向键前进。页码、目录和续读仍按书籍的章节顺序计算。[Apple Books 资产指南](https://help.apple.com/itc/booksassetguide/en.lproj/itc078b6673e.html)

可重排 EPUB 在原书的 `html` 或 `body` 声明竖排时，阅读窗口使用书内 XHTML 和样式，保留竖排标点、注音和横排数字组合。右起与左起竖排按各自的方向翻页。宽窗可展开真实双页，窄窗切回单页，末尾只剩一页时居中显示。竖排选字可复制、查找、翻译、添加高亮或笔记，选区以原书文字为准。[Apple Books 文字方向](https://help.apple.com/itc/booksassetguide/en.lproj/itc7e9ec52f7.html)

EPUB 以分页方式阅读时，会先显示当前章，后台逐章排版后在页脚显示全书当前页或跨页范围与总页数。本章余页仍单独显示。横竖混排的书按两种排版各自的实际页数累计，两种正文均可随窗口和原书要求采用单页或双页。配对在字向变化的章节边界结束。自动配对剩下的一张纸页居中，作者指定的位置继续保留，空白一侧不计入页码。单张图片构成的封面以一页显示原图，替代文字用于查找和辅助技术。点击页码、按 `Ctrl+G` 或在书内输入数字查找，都可以按全书页码跨章跳转。已打开的页码输入框会保留原有范围和草稿。单双页、窗口和字号变化后按新排版重算，正文留在原文位置。含滚动章节时，竖排部分显示章内页码。[Apple Books 阅读定位](https://support.apple.com/en-ae/guide/books/ibks5f526382/mac)

竖排 EPUB 在分页模式可按 `Ctrl+Shift+T`，或从「更多」打开本章页面缩略图。缩略图按当前字号、页幅和主题生成，浏览时保留正文位置。用方向键选择，按 `Enter` 跳页，页角可返回原文。竖排与横竖混排的多章书在计算全书页数时可用进度条跳章，分页完成后即可跨章逐页预览。松开滑块才跳到目标页，按 `Esc` 取消。单章竖排书可直接用进度条按页定位。[Apple Books iPad 底部拖动参考](https://support.apple.com/en-is/guide/ipad/ipadc8494b6b/ipados)

竖排 EPUB 可在「Aa 排版」中选择「横向滚动」。滚轮、方向键和触控滑动在一章内连续移动，页脚显示本章百分比。触控板斜滑按主方向移动，到达章尾或章首会停下，再滑一次可进入相邻章节。在相同窗口和排版下，仅切换阅读方式然后切回来会恢复精确滚动位置。如果切换后继续阅读，返回时以最新原文位置为准。相同窗口布局下重启后也会恢复具体滚动位置。整页插图同样记录书内位置，跨页的大图按图内位置恢复。书籍同时使用横排和竖排时，按各章的原文方向呈现。[Apple Books 滚动主题](https://help.apple.com/itc/booksassetguide/en.lproj/itccf6b30e09.html)

切换浅色、护眼、深色或系统主题时，竖排 EPUB 的纸色和正文同步更新。原书插图及仍清晰可读的强调色继续显示。切换主题后保留单双页布局、页码和原文位置。Windows 启用对比度主题时，正文和纸面采用系统配色。[Apple Books 页面外观](https://support.apple.com/en-lb/guide/books/ibks8923126d/mac)

可重排 EPUB 的横排正文支持 XHTML 的 `dir="rtl"` 和 `dir="ltr"`，包括章节继承、段落覆盖和行内文字。块元素也可用行内 CSS `direction` 指定方向。双页的翻页顺序由 EPUB 书脊控制。选字、查找和续读沿用原文字符位置。[EPUB 阅读系统规范](https://www.w3.org/TR/epub-rs-33/#sec-content-lang-dir)

双页中可用 `Tab` 和 `Shift+Tab` 按正反顺序访问正文和当前可见的链接。横排 EPUB 从竖排章节跳入后，可立即聚焦当前页的链接和可操作插图。竖排对页按实际可见纸页提供键盘焦点，切换焦点时正文保持原位。链接可用 `Enter` 打开。Windows UI Automation 可读取当前可见的分页正文，可选字的 PDF 与固定版式 EPUB 也提供正文和选区。辅助技术可定位到 PDF 当前页的文字位置。[Microsoft UI Automation 文本范围](https://learn.microsoft.com/dotnet/api/system.windows.automation.textpattern.getvisibleranges)

EPUB 的有效书内链接可跳到同章段落、其他章节的指定位置或章首。横排与竖排之间也可跳到原书标注的文字位置。跳转后可用页角往返。目标缺失或未显示时，阅读位置保留在原处。脚注与术语仍在原文旁显示。[Apple Books 页角往返](https://support.apple.com/en-sa/guide/books/ibks5f526382/mac) · [EPUB 3.3 容器内链接规范](https://www.w3.org/TR/epub-33/)

点击横排、竖排或 PDF 正文中已有的高亮，可在点中的文字旁改色、编辑笔记或移除高亮。移除高亮会保留笔记，删除笔记会保留高亮。添加新高亮时，选中文字后可用右键或 `Shift+F10` 打开操作。[Apple Books 标注交互参考](https://support.apple.com/guide/ipad/annotate-books-ipade2f8027b/26/ipados/26)

只添加笔记时，原文下方会显示细点线。单击对应的文字或点线可直接编辑。移除带笔记的高亮后，点线仍指向同一条笔记。

显示阅读工具后点击「标注」，也可按 `Ctrl+Shift+N`。本书标注按原文顺序排列，可搜索摘录或笔记，并筛选高亮或笔记。选中条目后按 Enter 或点击「前往标注」可回到原文。当前阅读窗口内切换筛选或条目时会保留未保存的笔记草稿。[Apple Books 标注列表](https://support.apple.com/en-euro/guide/books/ibks3975f128/mac)

用鼠标划选正文或 PDF 文字时，选区附近会浮出高亮、笔记、复制、查找和翻译。笔记可在原位编辑。临时关闭后，在同一本书重新选中同一段可继续编辑草稿。分页阅读中的标注和复制以当前纸页上的原文为准。[Apple Books 选区操作参考](https://support.apple.com/guide/ipad/annotate-books-ipade2f8027b/27/ipados/27)

原生版直接读取现有本机 SQLite 书库。TXT 和 PDF 可沿用旧版保存位置。EPUB 的旧版续读、书签和标注可通过 CFI 定位到原文。正文位置失效时，续读和书签可打开对应章节，标注跳转会提示找不到原文。原生版续读位置单独保存，并优先使用。

导入时按内容识别 TXT、EPUB、PDF、FB2、FB2.ZIP、HTML、XHTML、DOCX、ODT 和 CBZ。ODT 及其他可重排文档支持按章查找和续读。CBZ 按文件名自然排序，支持页码、缩略图、缩放、续读和已保存 OCR 文字的查找。

可离线阅读无 DRM 的 Kindle MOBI、AZW、AZW3（KF8）和单册 PDF 版 Print Replica（AZW4）。AZW4 交给固定版式阅读器显示原稿页。位于长路径的本机 PDF 与 AZW4 提取页也可通过原生文件流阅读。便携包包含 Kindle 解析组件，原始书籍与续读记录保留在本机。KFX 尚未接入。

EPUB 正文可显示书内 PNG、JPEG 和 GIF 首帧，包括 XHTML 内嵌 SVG 引用的位图。指向插图的链接、目录和原书页码会定位到实际图片。横排与竖排的普通书内插图可通过替代文字查找，打开结果后在图边显示描边。若目标图片无法定位，搜索仍显示结果，正文保留原阅读位置。插图参与单页、双页和连续阅读排版，可点击或用 `Tab` 聚焦后按 `Enter` 打开放大视图。作为链接的图片继续打开书中指定的目标。放大视图按需载入清晰版插图，最长边可达 3200 像素。触屏可用双指张合缩放、单指拖动平移，触控板可通过 Windows 的捏合和横向滚动手势查看插图。插图放大后，调整窗口尺寸仍可沿原图的同一位置继续看。按 `Esc` 回到原页和插图焦点。[Apple Books 插图缩放参考](https://support.apple.com/en-by/guide/books/ibksda067bed/9.0/mac/27)

打包需要 .NET 10 Windows x64 SDK、Visual C++ x64 可再发行文件和 npm 依赖。

```powershell
npm ci
dotnet run --project native/SeaReader.Native
./native/package-win.ps1
```

打包脚本生成 `release/windows-native.zip`。解压后打开 `SeaReader.exe`。包内带 .NET 桌面运行时、OCR 模型和按需启动的离线翻译组件。

GitHub Actions 的「Build and verify Windows native SeaReader」从当前源码恢复依赖并运行同一打包脚本。每次验证都从 ZIP 解压后启动，检查随包运行时、OCR 文件、翻译依赖的加载，以及 EPUB 和 PDF 多窗口。通过后可从运行记录下载 ZIP 与 SHA-256 文件。 [Windows 原生构建工作流](.github/workflows/windows-native-build.yml)

- PDF 支持原页查看、缩放、文本选取和全文搜索。扫描页可在「工具 → OCR」识别，并保存文字供搜索。
- OCR 自带中、英、日模型。翻译支持中、英、日互译，首次使用时按方向下载模型，下载后可离线翻译。
- 从书库导航可进入「订阅」和「下载」。RSS、OPDS、下载任务、临时预览及清理确认都在同一个书库窗口内。返回可继续浏览此前的书架和选中书目。

## 旧版 Electron 内测版

- 支持中、英、日图片文字识别。扫描 PDF 的识别结果可保存到对应页，并用于搜索。
- 翻译模型按语言方向下载并校验。加载已安装模型时无需联网。英译日模型约 640 MB，中译日会同时使用中译英模型。
- 订阅支持 RSS 2.0 和 OPDS 1.2。下载队列支持 HTTP、HTTPS 和 FTP，以及临时阅读和导入书库。

## 开发和打包

使用 Windows x64 和满足项目依赖要求的 Node.js 环境。

```powershell
npm ci
npm start
npm run package:win
```

安装包生成在 `release`。正式发布使用 `npm run release:win`，并在本地或 CI 中提供代码签名配置。

[Windows 开发与验收计划](SeaReader-Windows-开发计划.md)
