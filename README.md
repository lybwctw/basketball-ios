# Basketball Camera

iOS 16+ 后置相机，使用 Core ML 运行 YOLOv8n。轻点预览暂停或继续检测。关闭系统竖排方向锁定后支持左右横屏。

底部 Conf 调整置信度阈值，IoU 调整同类检测框的非极大值抑制阈值。左上角显示当前帧预处理、模型预测和后处理的毫秒数，不含首次模型加载和界面绘制。

在 GitHub Actions 的 Build iOS 运行记录中下载 BasketballCamera-unsigned，解压后使用自己的 Apple 账号签名安装 IPA。
