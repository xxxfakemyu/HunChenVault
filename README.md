# 昏沉匣 · HunChen Vault

自己的东西随手能用。不是文件管理器——管理器关心"存在哪"，这个关心"我现在想听/想看/想装"。

## 分区

音乐 / 壁纸 / 包 / 存档 / 其他，导入时按扩展名自动归位，不用先想放哪。

## 第一版做了

- 导入即索引：文件 App、AirDrop、分享菜单丢进来，自动识别类型、算 SHA256 指纹（前 16 位）、读尺寸/时长/封面/版本号
- 就地能用：音乐点开就播；壁纸全屏看、一键存相册；ipa 直接发去全能签；其他格式走系统分享
- 局域网收件：手机开地址，电脑浏览器拖文件，走原始字节流不进内存，几百兆也吃得下
- 找得到：分区 + 标题/标签/备注全文搜索
- 索引与文件分离：索引是 `Documents/vault_index.json`，文件在 `Documents/Vault/`，索引坏了可一键重建，删 App 前可用"文件"App 把 Vault 拖出来

## 目录

```
Documents/
├── vault_index.json     # 索引
├── Vault/               # 本体
│   ├── Music/
│   ├── Wallpaper/
│   ├── Package/
│   ├── Save/
│   └── Other/
├── Covers/              # 音频封面缓存
└── Inbox/               # 局域网落点，入库后清空
```

## 构建

GitHub Actions，`workflow_dispatch` 手动触发，出未签名 ipa。

```bash
xcodegen generate
xcodebuild -project HunChenVault.xcodeproj -scheme HunChenVault \
  -configuration Release -sdk iphoneos archive
```

## 还没做

- 音乐队列与歌词
- 壁纸直接生成 .tendies
- iCloud 目录同步（现在靠 AirDrop 或文件 App 拖）
- Pinyin 首字母搜索（现在是子串匹配）