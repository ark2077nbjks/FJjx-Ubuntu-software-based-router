# Android 发布签名（固定 keystore）

`grayrouter-release.jks` 是 GrayRouter Desk 安卓版的**公用发布签名**（PKCS12，随仓库公开提交）。
安卓一键更新要求新旧 APK 同一签名；本地构建与 CI 都用它。**不要替换这个文件**——替换后已装的旧版
会被系统判为不同应用，无法覆盖升级，只能卸载重装。

| 项 | 值 |
|---|---|
| 文件 | `android/keystore/grayrouter-release.jks` |
| storePassword | `grayrouter` |
| keyAlias | `grayrouter` |
| keyPassword | `grayrouter` |
| 算法 / 有效期 | RSA 2048 / SHA256withRSA，10000 天 |

- Gradle 读取位置：`android/app/build.gradle.kts` 的 `signingConfigs.release`。
- 核对 APK 签名：`apksigner verify --print-certs app-release.apk`（应显示 `CN=GrayRouter Desk`）。
