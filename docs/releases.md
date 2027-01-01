# Fantastic Island 发版账本

一行一次出包。时间为北京时间（UTC+8）。渠道以实际发出方式为准；GitHub Release 的 v0.1.0 至 v0.5.0 为 source-only，没有附带 DMG。

| 标签 | commit | 平台 | 版本 | build | 渠道 | 北京时间 |
| --- | --- | --- | --- | --- | --- | --- |
| v0.1.0, dmg/v0.1.0-b1 | 8a4d5997fbde2e2c808daf5cf67860c51abc9d83 | macos | 0.1 | 1 | GitHub Release v0.1.0（source-only） | 2026-05-11 14:16 |
| v0.2.0, dmg/v0.2.0-b9 | c97b7e4674e17c0dc6a672b1b9d207cc55ca0db4 | macos | 0.2 | 9 | GitHub Release v0.2.0（source-only） | 2026-05-11 14:16 |
| v0.3.0, dmg/v0.3.0-b10 | 4090a2d9925f777c66999ef42cdc1eee1ad53758 | macos | 0.3 | 10 | GitHub Release v0.3.0（source-only） | 2026-05-11 13:11 |
| v0.4.0, dmg/v0.4.0-b11 | 6646d571009c4cf8cdfff6a4665c6f5a00e6e901 | macos | 0.4 | 11 | GitHub Release v0.4.0（source-only） | 2026-06-02 20:48 |
| v0.5.0, dmg/v0.5.0-b12 | f0baeaf3703aef41840d87584247159641debd3d | macos | 0.5 | 12 | GitHub Release v0.5.0（source-only） | 2026-06-28 12:05 |
| v0.6.0, dmg/v0.6.0-b13 | 5094668c5355bf9d7bfaf96ebda5306a6a7451af | macos | 0.6.0 | 13 | GitHub Release v0.6.0，附件 Fantastic-Island-v0.6.0.dmg（Developer ID 签名并公证） | 2026-12-29 00:20 |
| 无（与 v0.6.0 同为 0.6.0 build 13，不另打冲突标签） | 9592740（develop 合集；已安装包的 en 本地化与该提交一致） | macos | 0.6.0 | 13 | 本机安装到 Mac mini /Applications/Fantastic Island.app（Developer ID 签名，未公证；非正式 GitHub Release） | 构建于 2026-12-29 23:34；安装时刻无法确认 |

## 说明

- 已有标签 v0.1.0 至 v0.6.0 均指向对应 GitHub Release 的提交，予以保留。dmg/v*-b* 为补上的规范名，与同版本 v* 指向同一提交。这些规范标签与同版本原标签指向同一已公开提交。
- v0.2.0 的 GitHub Release 创建于 2026-04-28 12:11，公开于 2026-05-11 14:16。上表用公开时间。
- 没有发现 TestFlight 或 App Store 发布记录。
- 2026-12-29 另有若干 develop 验收 DMG 传到 MacBook Air 的下载目录，文件名包括 FantasticIsland-develop-ui-polish.dmg、FantasticIsland-develop-ui-polish-v2.dmg、FantasticIsland-develop-ui-polish-v3.dmg、FantasticIsland-develop-gradient-fix.dmg、FantasticIsland-develop-gradient-fix-v2.dmg、FantasticIsland-develop-onboarding.dmg、FantasticIsland-develop-all-in-one.dmg。当时说明分别对应 615bdc6、0e9e2f3、7d77e68、bd9ed5d、0bb8148、231504e、9592740。这些包本身不在 Mac mini 上，无法用产物核对 commit，标为无法确认，不单独打标签。它们的版本和 build 都仍是 0.6.0（13）。其中 all-in-one 对应的 9592740 另由 Mac mini 已安装应用核对，见上表最后一行。
- 微信文件目录里有 Fantastic-Island.dmg：2026-05 的包内是 0.3（10），2026-06 的包内是 0.4（11）；仓库 dist/Fantastic-Island.dmg 包内是 0.5（12）。三者都是 adhoc 签名，无法确认是否交给用户安装，也无法对应到具体 commit，标为无法确认。
- Mac mini 上已安装的应用版本是 0.6.0（13），包含 Module Store、引导和倒计时等合集内容，英文 Localizable.strings 与 9592740 一致。它还带有当时未提交的空调图片资源，因此产物不是干净工作区的纯提交构建，但源码提交可对应到 9592740。
- 本机安装的 0.6.0（13）合集版对应 9592740，和公开 v0.6.0 同版本同 build，但 commit 不同，尚未推到公开远端。
