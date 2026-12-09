# CUSTOM-CHANGES · 城市优先投递说明（Get Jobs / Boss 直聘）

> 本文件记录 2026-12-08 的一次改造：把"只投杭州的产品经理岗"改成
> **覆盖全部关键词 × 按城市逐个搜索（江浙沪 + 深圳优先）**。

## 一、原来的问题出在哪

从 `target/logs/get-jobs.log` 和 `boss_data` 表取证，结论是三件事叠加：

1. **关键词循环本身没坏**，9 个关键词都进了循环。但第 1 个关键词投到一半时，
   **浏览器/标签页被关闭**（`TargetClosedError: Target page, context or browser has been closed`），
   之后 Worker 手里那个 `Page` 引用就变成了僵尸引用，
   剩下 8 个关键词每个空转 45 秒，最后全部报"岗位列表始终未出现"。
   → 表现为"只有第一个关键词生效"，也就是只投"AI产品经理"。

2. **Boss 的"全国"搜索不是真·全国**。`city=100010000` 这个档位，
   Boss 实际按账号当前定位城市出结果。实测一天里投出去 86 个杭州、只有洛阳 1 个、石家庄 1 个。
   → 表现为"只投杭州"。

3. **投递语料确实偏"产品经理"**：搜索词只有"AI产品经理"一个，
   再叠加 AI 提示词里"期望方向=AI产品经理"，所以投出去的岗位几乎都是产品经理。

## 二、现在的投递策略

`Boss.execute()` 不再是"一个城市 × 一个关键词"，而是 **城市 × 关键词矩阵**：

```
for 每个关键词:
    for 每个城市（优先城市在前，「全国」在后）:
        搜索该城市下该关键词的岗位 → 逐个投递
```

- **优先城市**：`上海,杭州,苏州,南京,深圳`（可改），逐个用真实城市编码去搜，
  所以拿到的是真·上海、真·苏州的岗位。
- **「全国」兜底**：排最后。搜全国时会把"工作地属于优先城市"的岗位直接跳过
  （日志：`被跳过：工作地属于优先城市[上海]，已在该城市单独投递过`），
  把每日额度留给真正没覆盖到的城市。
- **浏览器被关掉后自愈**：`TargetClosedError` 会触发一次浏览器重建，
  然后把当前这个"城市 × 关键词"组合重跑一遍，不再整轮作废。

## 三、新增的可配置项

面板"Boss 直聘 → 配置"里新增三项（数据库 `boss_config` 表）：

| 字段 | 默认值 | 含义 |
| --- | --- | --- |
| `preferred_cities` | `上海,杭州,苏州,南京,深圳` | 优先城市，逗号分隔中文名，按顺序优先投递 |
| `max_deliver_per_pair` | `3` | 每个「城市 × 关键词」组合最多投递几个 |
| `max_daily_deliver` | `150` | 当天累计投递上限，达到就停（0=不限） |

配套的行为参数（代码内常量/推导）：

- 每个组合最多**检查** `max_deliver_per_pair × 5`（至少 10）张岗位卡片；
  够用就停，不再把整页 300 个都翻出来。
- 没投出去的岗位只点开看一眼，停顿按 `wait_time / 2`；
  真投出去的岗位仍按完整 `wait_time` 随机停顿（`5~10` 秒），
  避免把 Boss 风控刷出来。

## 四、怎么调

| 想要的效果 | 怎么调 |
| --- | --- |
| 更快跑完一轮 | 把"工作城市等待时间"（wait_time）从 10 调到 3~5 |
| 每个城市多投几个 | `max_deliver_per_pair` 调到 5~8 |
| 只投江浙沪 + 深圳，不要外地 | "优先城市"填全（上海,杭州,南京,苏州,无锡,宁波,温州,嘉兴,绍兴,金华,台州,湖州,衢州,丽水,舟山,深圳），工作城市选"全国"，并把 `max_deliver_per_pair` 调小 |
| 放宽到全国 | "优先城市"清空，只用面板上的工作城市 |
| 防止一天投太多被风控 | `max_daily_deliver` 保持 150 或更低 |

## 五、注意事项

- Boss 单账号每天打招呼次数有限（约 150 次），超了会被风控甚至限制，
  所以默认组合数 = 5 优先城市 + 全国 = 6 个城市档 × 9 个关键词 = 54 个组合，
  每组最多投 3 个 ≈ 162，正好由每日上限兜住。
- 一轮全量跑完大约 2.5~3 小时（wait_time=10 时）。这是无人值守的批处理，
  别在跑的时候把自动化用的那个 Chrome 窗口关掉——现在关掉会自动重建并续跑，
  但重建要十几秒。
- 新增字段的数据库列由 `BossService.ensureRepeatChatColumn()` 在启动时自动补齐，
  旧库不需要手动迁移。

## 六、回滚

改动集中在：

- `src/main/java/com/getjobs/worker/boss/Boss.java`（矩阵编排 + 浏览器自愈 + 城市跳过）
- `src/main/java/com/getjobs/worker/boss/BossConfig.java`（新增三个字段）
- `src/main/java/com/getjobs/application/entity/BossConfigEntity.java`（新增三列）
- `src/main/java/com/getjobs/application/service/BossService.java`（建列 + 装载 + 计数）
- `src/main/java/com/getjobs/worker/service/BossJobService.java`（注入页面重建通道）
- `front/app/boss/page.tsx`（面板新增三项设置）
- `src/main/resources/defaults/page-config.json`（新装时的默认值）

用 `git diff` / `git checkout -- <文件>` 即可回到官方原版。
