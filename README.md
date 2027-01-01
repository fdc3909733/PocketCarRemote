# 口袋遥控（Pocket Car Remote）· iOS 版

把安卓「口袋车控」的控车能力，延伸到 iPhone 上使用。

---

## 一、先说清楚：能做什么，不能做什么

**能做**：在 iPhone 上看到车况（锁态/电量/续航/车内温度），一键下发 锁车 / 解锁 / 空调 / 寻车，还能记录停车位。

**不能做**：iPhone 直接控车。iOS 没有 Shizuku 这种系统特权，第三方 App 读不到车企官方 App 的小组件、也不能模拟点击。所以真正的执行仍在安卓侧：一台常开旧手机跑口袋车控，收到指令后去点官方小组件按钮。

链路：

```
iPhone（本 App）
   │ POST /cmd?action=lock
   ▼
中转服务（relay-server/server.js，跑在家里 NAS / 路由器 / 小主机）
   │ 队列
   ▼
常开安卓机（口袋车控 + Shizuku）
   │ 点官方小组件 → 车辆
   └─ POST /report 回传车况
```

---

## 二、三步拿到 .ipa 文件

### 第 1 步：把工程推到 GitHub（约 2 分钟）

新建一个仓库，把本目录全部文件传上去（`.github/workflows/build-ipa.yml` 必须保留）。

### 第 2 步：等 Actions 自动编译（约 5 分钟）

推上去后自动开始，也可以到仓库 **Actions → Build IPA → Run workflow** 手动触发。

它会用 GitHub 免费的 macOS 机器：装 XcodeGen → 生成工程 → `xcodebuild` 编译 → 打成 `PocketCarRemote-unsigned.ipa`。

### 第 3 步：下载 ipa

在 Actions 运行记录页面底部 **Artifacts → PocketCarRemote-ipa** 下载，解压即得 `.ipa`。

> 这个 ipa 是**未签名**的。苹果要求安装前必须有签名，所以还需要下一步。

---

## 三、装机（这一步只能用你的 Apple ID）

iPhone 不认未签名的 ipa，必须盖一次你的 Apple 签名。免费的 Apple ID 也能盖，代价是 **7 天要重签一次**。

1. 电脑装 **Sideloadly**（sideloadly.io，Windows 可用，不需要 Mac）
2. 手机连电脑，把 `PocketCarRemote-unsigned.ipa` 拖进 Sideloadly
3. 填你的 Apple ID，点 Start
4. 手机上到 **设置 → 通用 → VPN与设备管理** 里信任该开发者
5. 打开 App（首次会提示不受信任的开发者，信任后即可）

不想每 7 天重签，就买 Apple Developer Program（99 美元/年），有效期 1 年。

> 签名证书由苹果签发，只能绑定你自己的 Apple ID，任何人替不了——包括我。

---

## 四、启动中转服务

```bash
cd relay-server
TOKEN=换成你的口令 node server.js
```

默认监听 `8787`。跑起来后，在 App 的「设置」页填：

```
http://<这台机器的局域网 IP>:8787?token=换成你的口令
```

然后点「保存并测试连接」。

接口自测：

```bash
curl -X POST "http://127.0.0.1:8787/cmd?action=lock&token=你的口令"
curl "http://127.0.0.1:8787/pending?token=你的口令"
curl -X POST "http://127.0.0.1:8787/report?token=你的口令" \
     -d '{"locked":true,"battery":78,"rangeKm":410,"cabinTemp":22.5}'
curl "http://127.0.0.1:8787/status?token=你的口令"
```

---

## 五、安卓端怎么接

中转只负责转发，安卓上还需要一个小轮询器，例如 **Tasker / MacroDroid**：

1. 每 3 秒 `HTTP Request GET http://<中转>/pending?token=xxx`
2. 返回的 `commands` 里有 `action` 时，触发口袋车控对应的磁贴（用 Tasker 的快捷方式动作）
3. 执行完 `POST /report` 把车况回传

这一步依赖你具体的车机和品牌适配包，需要单独调。

---

## 六、目录结构

```
PocketCarRemote/
├── project.yml                       # XcodeGen 工程描述
├── Sources/
│   ├── PocketCarRemoteApp.swift      # 入口
│   ├── Models.swift                  # 控车动作、车况模型
│   ├── RelayClient.swift             # 与中转服务的通信
│   ├── ParkingStore.swift            # 停车卡片（对齐安卓 ParkingCard）
│   └── ContentView.swift             # 控车页 / 停车页 / 设置页
├── relay-server/
│   └── server.js                     # 零依赖中转服务（已实测跑通）
└── .github/workflows/build-ipa.yml   # 云端 macOS 编译出 ipa
```

---

## 七、常见问题

**Q：编译报 `No such module 'SwiftUI'`？**
A：确认 workflow 用的是 `macos-14`（自带 Xcode 15）。不要换 ubuntu。

**Q：编译成功但装不上？**
A：装的是未签名包。按第三节用 Sideloadly 签一次。

**Q：7 天后打不开了？**
A：免费账号签名过期，重新签一次即可，数据不会丢。

**Q：能不能不依赖安卓机？**
A：那只能走车企官方 iOS App，或者逆向各家远程控车接口（不稳定、有风控），本工程不采用。
