# 回声 · AI 语音跟随提词器

一款本地优先的 iPhone 口播提词 App：你对着镜头说话，提词文字会听着你的声音自动往下走；临场发挥时它会耐心等你回到稿件。

- **AI 语音跟随**：设备端语音识别 + 中文分词容错匹配，不上传音频
- **匀速滚动 / 手动翻页**：语音不方便时的备选方式
- **边提词边录像**：前后摄像头，提词文字不会进入成片
- **试读模式**：不录像先练一遍
- **稿件库**：本地保存、TXT 导入导出、JSON 全量备份
- 无账号、无服务器、无广告、无第三方统计

## 目录

| 路径 | 内容 |
|---|---|
| [`ios/`](ios/) | iOS 原生 App（SwiftUI，iOS 17+），**主产品**，详见 [ios/README.md](ios/README.md) |
| [`.github/workflows/ios.yml`](.github/workflows/ios.yml) | 云端编译、单元测试、模拟器截图 |
| `app/` 等 | 早期网页版原型（vinext / Next 风格），可用 `npm install && npm run dev` 运行 |

## 状态

- [x] 核心功能与单元测试
- [x] App 图标、隐私清单（PrivacyInfo.xcprivacy）、权限说明
- [ ] 真机验证摄像头录像 + 语音跟随
- [ ] Apple Developer 账号、签名、App Store Connect 资料
- [ ] 隐私政策 / 技术支持网页

## 作者 / Author

Created by **Bryce Yu (野生Bryce)** · [GitHub](https://github.com/BryceYuuu) · [YouTube](https://www.youtube.com/@humanpatch3) · [X](https://x.com/humanpatch_) · [Threads](https://www.threads.com/@bryceyzy) · [Dev.to](https://dev.to/humanpatch) · 微信公众号：`野生Bryce`
