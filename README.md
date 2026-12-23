# Basketball Camera

iOS 16+ 后置相机，使用 Core ML 运行 YOLOv8n。轻点预览暂停或继续检测。关闭系统竖排方向锁定后支持左右横屏。

底部 Conf 调整置信度阈值，IoU 调整同类检测框的非极大值抑制阈值。左上角显示当前帧预处理、模型预测和后处理的毫秒数，不含首次模型加载和界面绘制。

在 GitHub Actions 的 Build iOS 运行记录中下载 BasketballCamera-unsigned，解压后使用自己的 Apple 账号签名安装 IPA。

## 每轮迭代交付

在 Windows 上推送会触发 Build iOS 的提交后，用 PowerShell 7 执行 `./Download-Build.ps1`。脚本使用 Git 的 GitHub 登录，等待当前提交对应的构建，校验并下载到 `build/<短提交号>-<运行编号>/`。也可以在 Actions 页面下载 BasketballCamera-unsigned 和 BasketballCamera-previews 两个附件。

- BasketballCamera-unsigned.ipa 是未签名真机包。
- portrait.png 和 landscape.png 是模拟器中的 SwiftUI 竖屏和横屏截图。球场、目标、轨迹与耗时为模拟数据，不能用于判断模型性能。
