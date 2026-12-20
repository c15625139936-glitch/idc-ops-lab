# 虚拟机房拓扑图

> 三张图分别对应考纲的三个技术模块：供电（15%+15%）、制冷（15%+15%）、弱电（15%+15%）。
> 所有参数取自 `../datacenter.yaml`，改参数后图上的数字要跟着改。

---

## 图 1：电气单线图（10kV 进线 → 机柜 PDU）

这是 A 级机房的标准拓扑：**双路市电 + 2N 变压器 + 2N UPS + N+1 柴发**。

```mermaid
flowchart LR
    subgraph SRC["① 市电引入 · 一类市电"]
        M1["变电站 A<br/>110kV/10kV<br/>母线段 I"]
        M2["变电站 B<br/>110kV/10kV<br/>母线段 II"]
    end

    subgraph MV["② 中压配电 · 10kV 开关柜（五防联锁）"]
        MV1["进线柜 + 计量柜<br/>+ PT 柜"]
        MV2["进线柜 + 计量柜<br/>+ PT 柜"]
    end

    subgraph TR["③ 变压器 · 4 × 1250kVA（Dyn11, 6%）"]
        T1["T1 1250kVA"]
        T2["T2 1250kVA"]
        T3["T3 1250kVA"]
        T4["T4 1250kVA"]
    end

    subgraph LV["④ 低压配电 · 0.4kV"]
        LV1["低压柜 A<br/>母联常开"]
        LV2["低压柜 B"]
    end

    subgraph UPS["⑤ UPS · 2N（每路 3×400kVA, N+1）"]
        UA["UPS A 路<br/>1200kVA<br/>负载率 67%"]
        UB["UPS B 路<br/>1200kVA<br/>负载率 67%"]
        BA["电池组 A<br/>4 串 × 40 节<br/>15min 后备"]
        BB["电池组 B<br/>4 串 × 40 节<br/>15min 后备"]
    end

    subgraph GEN["⑥ 柴油发电机组 · 2 × 2000kVA（N+1）"]
        G1["柴发 G1<br/>启动 ≤15s"]
        G2["柴发 G2"]
        ATS["ATS 双电源切换<br/>机械 + 电气联锁<br/>防反送电"]
    end

    subgraph DIST["⑦ 末端配电"]
        RH1["列头柜 × 10<br/>每柜 80kW"]
        PDU["机柜 PDU<br/>A/B 双路<br/>100 柜 × 8kW"]
    end

    M1 --> MV1 --> T1 & T2
    M2 --> MV2 --> T3 & T4
    T1 & T2 --> LV1 --> UA
    T3 & T4 --> LV2 --> UB
    G1 & G2 --> ATS
    ATS -.市电失电时投入.-> LV1 & LV2
    UA --- BA
    UB --- BB
    UA --> RH1
    UB --> RH1
    RH1 --> PDU
```

**读图要点（考点密集）**

| 位置 | 为什么这么设计 | 对应考点 |
|---|---|---|
| 双路市电来自**不同变电站** | 同一变电站的两段母线不算真冗余，上级故障会同时失电 | 一类市电定义 |
| 4 台变压器分成两组各 2 台 | 组内 N+1，单台检修不影响；两组之间 2N | N+1 vs 2N 的区别 |
| 低压母联「常开」 | 正常运行时两组独立，一路失电才合母联（互投）；常闭则失去 2N | 运行方式 |
| UPS 每路 3×400kVA | 负载 816 kVA 占 1200 kVA 的 68%；但坏 1 模块只剩 800 kVA（792 kW）**低于 808 kW 负载** → 短暂过载后转静态旁路。这是「名义 N+1、实际 N 不足」的经典陷阱 | N+1 冗余计算 |
| 电池 15 分钟 | GB 50174 A 级最低要求；够撑到柴发带载（≤15s）+ 有余量 | 后备时间 |
| 柴发 ≤ 2000kVA 带 1069kVA UPS | UPS 容量 / 柴发容量 = 53%，低于 70% 红线 | **柴发带 UPS 的 70% 规则** |
| ATS 机械 + 电气联锁 | 防止柴发电反送到市电网，会打死检修人员 | **防反送电** |

---

## 图 2：冷冻水系统（冷源 → 末端）

```mermaid
flowchart LR
    subgraph HEAT["热源"]
        IT["IT 设备 800kW<br/>100% 显热"]
        CRAH["精密空调 CRAH ×11<br/>10 用 1 备<br/>单台 100kW 显冷"]
    end

    subgraph LOOP["冷冻水循环 · 12℃ 供 / 18℃ 回"]
        CHWP["冷冻水泵 ×3（2 用 1 备）<br/>15kW/台"]
        SUP["分水器"]
        RET["集水器"]
    end

    subgraph PLANT["冷源 · 2 × 300RT 离心机（N+1）"]
        CH["冷水机组<br/>300RT = 1055kW<br/>COP 6.0"]
    end

    subgraph REJECT["排热 · 冷却水系统"]
        CWP["冷却水泵"]
        CT["冷却塔 ×2（N+1）<br/>逼近度 4℃<br/>设计湿球 28℃"]
    end

    IT -->|热风 30℃| CRAH
    CRAH -->|冷风 20℃ 地板下送风| IT
    CRAH -->|回水 18℃| RET
    RET --> CHWP --> CH
    CH -->|供水 12℃| SUP --> CRAH
    CH -->|冷凝热| CWP --> CT
    CT -->|冷却水| CWP
```

**这条链上每一环都是考点**

- **为什么供回水 12/18℃ 而不是 7/12℃**：提高供水温度可以直接提高冷机蒸发温度，COP 从 5.0 升到 6.0 以上；配合冷通道封闭，机房不需要那么低的温度。这是现代数据中心降 PUE 的第一手段（「高温冷冻水」）。
- **300RT 从哪来**：热负荷 835kW ÷ 3.517 = 237RT，加 10% 余量 → 261RT；选 300RT 标准机型。
- **为什么冷却塔按湿球温度设计**：冷却塔的极限出水温度 = 湿球温度 + 逼近度。深圳设计湿球 28℃ → 出水 32℃，这个值决定了冷凝温度，进而决定 COP。**所以同一个机房在深圳和哈尔滨的 PUE 天生不一样。**

---

## 图 3：动环监控链路（阶段五要把它跑起来）

```mermaid
flowchart TB
    subgraph FIELD["现场层 · 传感器与设备"]
        TH["温湿度传感器<br/>100 柜 × 2 点 = 200 点"]
        LEAK["漏水检测<br/>20 个区域"]
        SMOKE["烟感<br/>40 点"]
        DOOR["门禁<br/>8 门"]
        CAM["视频监控<br/>24 路"]
        PM["电量仪<br/>12 台"]
        UPSD["UPS<br/>6 台"]
        CRAHD["精密空调<br/>11 台"]
    end

    subgraph ACQ["采集层 · 协议转换"]
        MOD["Modbus RTU/TCP<br/>电量仪 · 空调 · 温湿度"]
        SNMP["SNMP v2c/v3<br/>UPS · 交换机"]
        DI["干接点 / DI 模块<br/>漏水 · 烟感 · 门禁"]
        ONVIF["ONVIF / RTSP<br/>视频"]
    end

    subgraph PLAT["平台层 · 动环监控"]
        DCIM["DCIM 平台<br/>数据入库 · 联动逻辑"]
        RULE["告警引擎<br/>分级 · 抑制 · 升级"]
        DASH["值班台大盘<br/>热力图 · PUE · 单线图"]
    end

    subgraph ACTION["处置层"]
        SMS["短信 / 电话 / 企微<br/>15 分钟响应"]
        MOP["EOP 应急预案<br/>自动调取"]
        TICKET["工单系统"]
    end

    TH & LEAK & SMOKE --> DI
    PM & CRAHD --> MOD
    UPSD --> SNMP
    CAM --> ONVIF
    DOOR --> DI
    MOD & SNMP & DI & ONVIF --> DCIM
    DCIM --> RULE --> SMS
    RULE --> MOP
    RULE --> TICKET
    DCIM --> DASH
```

**为什么弱电监控占 15% 而且这么重要**

机房 90% 的重大事故不是"设备突然坏"，而是"早有征兆没人看见"。动环监控的价值不在采集，在**告警分级与抑制**：

- **分级**：紧急（市电中断、漏水、烟感）/ 重要（UPS 转电池、空调故障）/ 次要（温度偏高）/ 提示（门禁超时未关）
- **抑制**：市电一断，UPS 转电池、空调切换、几十条告警同时刷屏。如果不抑制，值班员根本分不清哪条是根因。抑制规则的作用就是让**根因告警压过衍生告警**——这是阶段五要动手做的核心逻辑。
- **升级**：15 分钟未响应自动升级到二线，30 分钟到值班经理。这条 SLA 是运维合同的硬条款。

---

## 图 4：机房功能分区（对应「数据中心概述」5%）

```mermaid
flowchart TB
    subgraph DC["SZ-AZ1-M2 模块"]
        direction LR
        subgraph CORE["主机房区（白区）"]
            R1["机柜区<br/>100 柜"]
            NOC["网络核心区<br/>MDA/HDA"]
        end
        subgraph SUPPORT["支持区（灰区）"]
            ELEC["变配电室<br/>变压器 · 低压柜"]
            UPSR["UPS 室<br/>UPS · 电池组"]
            MECH["制冷机房<br/>冷机 · 水泵"]
            GENR["柴发机房<br/>+ 储油罐"]
        end
        subgraph AUX["辅助区"]
            ECC["ECC 总控中心"]
            STORE["备件库"]
            MAINT["维修间"]
        end
        subgraph ADMIN["行政管理区"]
            OFFICE["办公区"]
        end
    end
    CORE --- SUPPORT --- AUX --- ADMIN
```

**分区原则（考点）**：主机房与支持区必须做**防火分隔**（不同防火分区），UPS 室和电池室要独立通风（氢气泄放），柴发机房要考虑**噪声与排烟**朝向，储油罐按 8 小时满载用油配置。
