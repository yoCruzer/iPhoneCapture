# iPhone 长截图

将重叠截图或滚动录屏转换为长图。预览可以放大，待确认的接缝可以手动对齐。导出原宽 PNG 前可以裁剪首尾、遮盖隐私。长图超出单张边界时可按顺序分段，草稿保存在本机。

录屏通过控制中心录制，再从系统选择器导入。转换支持竖向视频，所选时长最多 60 秒。截取多个画面时请保持宽度一致，给相邻截图保留一段相同内容。录屏里的跳段会分开显示，可以单独导出已捕获的片段。

## 本地开发

打开 `iPhoneCapture.xcodeproj`，选择 `iPhoneCapture` scheme。最低系统版本是 iOS 18。首次真机运行时，在 Signing & Capabilities 中选择拥有此 Bundle ID 的开发团队。

```sh
swift test -c release
xcodebuild -project iPhoneCapture.xcodeproj -scheme iPhoneCapture -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project iPhoneCapture.xcodeproj -scheme iPhoneCapture -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test
```

测试样本由代码合成，包括有已知位移、固定栏和独立行标记的截图与录屏。视频测试实际使用 AVFoundation 编码和解码，运行环境需要支持 H.264。GitHub Actions 验证拼接、视频处理、本地存储和无签名 iPhone 构建。

[隐私说明](PRIVACY.md)

## 本地测试素材与验收

在已经安装 iOS 27.0 的 Mac 上，可以给独立测试模拟器放入合成相片与录屏，检查系统选择器、录屏裁剪、转换和编辑预览。请将 `SIMULATOR_ID` 设为该测试模拟器的标识符。

```sh
IPHONECAPTURE_SIM_FIXTURES=/tmp/long-screenshot-fixtures swift test -c release --filter testWriteOptionalSimulatorFixtures
xcrun simctl addmedia "${SIMULATOR_ID}" /tmp/long-screenshot-fixtures/{Shot-1.png,Shot-2.png,Shot-3.png,Scrolling.mov}
TEST_RUNNER_IPHONECAPTURE_PHOTOS_SEEDED=1 xcodebuild -project iPhoneCapture.xcodeproj -scheme iPhoneCapture -destination "id=${SIMULATOR_ID}" -parallel-testing-enabled NO -only-testing:iPhoneCaptureUITests/LongScreenshotUITests/testImportSyntheticPhotosAndRecording test
```

2026 年 12 月 8–9 日使用 Apple 芯片 Mac、macOS 27.0.1、Xcode 27.2 验证。截图和编码录屏各 30 组真值样本全部正确重建，20 组重复或无重叠的截图触发待确认。另验证了录屏跳段、取消、分段导出、隐私遮盖、草稿恢复和损坏素材的处理。iOS 27.0 上，iPhone 18 Pro 与 iPhone SE（第 3 代）各通过示例编辑和录屏入口两项界面测试。iPhone 18 Pro 另通过相册选图与相册录屏导入，录屏转换后的尺寸与原始滚动位置一致。

`NOT_RUN` 项包括 iOS 18 真机兼容、低配真机性能与峰值内存、真实 iCloud 素材下载失败、相册权限拒绝、实际存储耗尽、VoiceOver 人工复核及五人首用观察。

## Xcode Cloud 标签归档

`Tag Archive` 监听远端以 `v` 开头的 Git 标签。它通过共享的 `iPhoneCapture` scheme 执行 iOS 归档，分发用途是 TestFlight 内部测试。TestFlight 测试组单独在 App Store Connect 管理。

准备好发布提交后，对该提交创建并推送标签，例如：

```sh
git tag -a v1.0.0 -m "Long Screenshot 1.0.0"
git push origin refs/tags/v1.0.0
```

需要为 App Store 版本选择构建时，在 App Store Connect 的 Xcode Cloud 中，从已验证的 `main` 提交手动运行 `App Store Archive`。该工作流程使用同一个 scheme，以「App Store Connect」为归档的分发准备选项。Apple 处理完毕后，在「分发」的版本页关联该构建，版本页会读取构建内的 App 图标。
