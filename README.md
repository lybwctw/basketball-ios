# Basketball Camera

iPhone 竖屏相机默认使用 Core ML 运行 YOLOv8n。iOS 27 及以上真机可切换到 Core AI。轻点画面暂停或继续检测，左下角切换灰度预览，右下角翻转相机。模型始终接收彩色帧。

FPS 按实际完成的检测计数。每帧耗时包含图像预处理、模型执行和检测框筛选，排除首次模型加载和界面绘制。球类统一显示为橙色 sports ball。

在 GitHub Actions 的 Build iOS 运行记录中下载 BasketballCamera-unsigned，解压后使用自己的 Apple 账号签名安装 IPA。
