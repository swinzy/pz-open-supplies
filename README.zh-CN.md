# OpenSupplies

<p align="center">
  <a href="README.md">English</a> ·
  <a href="README.uk.md">Українська</a>
</p>

<p align="center">
  <img src="preview.png" alt="OpenSupplies" width="240">
</p>

<p align="center">
  <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3864604039"><img src="https://img.shields.io/badge/Steam_%E5%88%9B%E6%84%8F%E5%B7%A5%E5%9D%8A-%E8%AE%A2%E9%98%85-2a475e?style=for-the-badge" alt="Steam 创意工坊: 订阅"></a>
</p>

## 给故事 mod 用的事件引擎，单独安装什么也不会发生。

故事 mod 决定**什么时候**、**在哪里**、**有什么**。OpenSupplies 负责选时间和地点，等有人靠近时把所有东西放好，只放一次，之后再清理。

**玩家：** 只有别的 mod 需要它时才用装，比如[物资归我（Supplies4Us）](https://steamcommunity.com/sharedfiles/filedetails/?id=3864607331)。

## 能做什么

- **时间：** 按平均间隔随机、固定间隔、只发生一次，或者由脚本、管理员触发。
- **地点：** 公路、农田、城镇、玩家附近，或者一个精确坐标。需要的话可以避开建筑和安全屋。
- **内容：** 箱子、车辆、僵尸、尸体、散落的物品和装了东西的包、布景、火和烟。
- **固定场景：** 对撞、连环追尾、四轮朝天、断成几截的残骸。每样东西都有自己的位置和角度，在哪条路上都能摆。
- **钥匙：** 可以在点火开关上、箱子里、尸体上，或者指定的某一只僵尸身上，不会弄丢。
- **僵尸：** 可以守在原地、看到人之前一动不动、不理会声音，或者四处游荡。
- **声音：** 可以让所有人听到并听出方向，也可以只让某些玩家，或者只让僵尸听到。
- **信号：** 每个阶段都会通知别的 mod，比如让电台播报坠机。
- **只放一次：** 服务器重启或崩溃，事件不会丢，也不会重复。

## 第一个事件

在 `mod.info` 里写上 `require=\OpenSupplies`，然后在 `media/lua/server/` 里放：

```lua
if isClient() then return end
require "OpenSupplies"

OpenSupplies.register("MyMod.Parcel", {
    when = { randomDays = 3 },
    where = { zones = { "TownZone" }, avoid = { safehouses = 50 } },
    what = { supplies = { { container = "militaryCrate", count = 2, items = { "Base.Axe", { "Base.Bandage", 3 } } } } },
})
```

其余内容见[编写故事 mod（英文）](docs/story-mods.md)。**接口还在测试阶段，以后可能会改。**

## 给服主

- 两个沙盒选项决定没人动过的物资什么时候消失：事件发生 10 天后，或者第一次有人靠近的 5 天后。事件多久发生一次，由故事 mod 决定。
- 管理员可以触发、查找和取消事件：右键点地面，选 **OpenSupplies**。单人游戏需要调试模式。

## 基本信息

- 适用于 Build 42（42.23.0 或更新）。单人、多人都可以。只用 Lua。
- 多人游戏：服务器和每个玩家都要装。一切由服务器决定。
- 可以中途加进已有的存档。游戏内支持英文和简体中文。
- [Steam 创意工坊](https://steamcommunity.com/sharedfiles/filedetails/?id=3864604039)
- 创意工坊 ID：`3864604039`
- 模组 ID：`OpenSupplies`

## 开发

- `luajit tests/run.lua`：不开游戏，检查逻辑。
- `tests/server/run.sh`：在真正的专用服务器上全部试一遍。
- `tests/client/corpses.lua`：用两个真实客户端，把尸体从事件的火里拖出来。
- `tests/OpenSuppliesTest`：一个示例 mod，每种功能都有一个例子。

## 许可证

代码：[MIT](LICENSE)。logo、海报和图标除外，见 [LICENSE-ARTWORK.md](LICENSE-ARTWORK.md)。
