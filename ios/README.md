# 悠悠音乐 · iOS 客户端

原生 SwiftUI + AVPlayer 实现的 iOS 客户端，与 Windows 端共用同一个悠悠账号（邮箱验证码登录，收藏 / 歌单 / 昵称 / 头像云端同步）。

- **支持系统**：iOS 16.0 及以上（iPhone 8 及之后机型、iPad）
- **当前版本**：5.2.1
- **安装方式**：下载未签名 IPA，用全能签 / ESign / AltStore 等工具签名安装
- **构建**：GitHub Actions 的 macOS runner 跑 XcodeGen + xcodebuild，产物推送到本仓库 `dist` 分支，workflow 见 `.github/workflows/ios-build.yml`

## 功能

- 推荐 / 排行榜 / 搜索（优先 QQ 会员音源，热门歌 0.3-0.6 秒出声）
- 歌单 / 专辑 / 歌手、每日推荐、私人漫游、历史记录
- 播放详情页：歌词（含按歌名兜底搜索）、十段均衡器音效（在线播放同样生效）、音量与系统音量联动、定时关闭
- 播放模式：单曲循环 / 列表循环 / 随机播放
- 锁屏与控制中心媒体控制：封面、歌名、进度拖动、上一曲 / 下一曲
- 下载：音频 + 封面 + 歌词一起保存，已下载列表可直接播放
- 评论、点赞、收藏歌单云端同步

## 开发

```bash
cd ios
brew install xcodegen
xcodegen generate
xcodebuild -project YouyouIOS.xcodeproj -scheme Youyou -sdk iphoneos -configuration Release CODE_SIGNING_ALLOWED=NO build
```

> 未签名 IPA 无法直接安装到设备，需要自签名。非官方客户端，与网易云音乐、QQ 音乐无任何关联。
