# MatchDesk 异地开机

在与被唤醒电脑同一局域网的常在线 Linux 设备上运行助手，例如已加入同一个 Tailnet 的树莓派。电脑需要启用网卡与固件的 Wake-on-LAN。有线网卡的 MAC 地址是设备目标。助手只接受已登记的设备名称，只在本机回环监听，由 Tailscale Serve 提供私网 HTTPS 和请求者身份。 [Tailscale 唤醒方案](https://tailscale.com/blog/wake-on-lan-tailscale-upsnap) · [Serve 身份头](https://tailscale.com/docs/features/tailscale-serve#identity-headers)

## 配置常在线设备

将本目录的 `wake_relay.py` 复制到 `/opt/matchdesk-wake/wake_relay.py`，以管理员身份在 `/etc/matchdesk-wake.json` 写入自己的配置。示例中 `source` 是**常在线设备的局域网地址和掩码**。

```json
{
  "allowed_users": ["owner@example.com"],
  "source": "192.168.42.2/24",
  "targets": {
    "game-pc": "02:11:22:33:44:55"
  }
}
```

Ubuntu 24.04 或有相应 systemd 功能的 Debian 可把 `matchdesk-wake.service` 复制到 `/etc/systemd/system/`，然后启用服务。配置可以仅让 root 读取，由 systemd 传给临时服务账号。

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now matchdesk-wake.service
sudo tailscale serve --bg 47800
```

在 Tailnet 的访问规则中只给需要唤醒的成员访问该设备的 HTTPS 入口。局域网助手端口始终为回环地址 `127.0.0.1:47800`。请求者设备使用有所有者的 Tailnet 登录，标记设备的请求通常没有用户身份头。若该节点已经配置了 Serve，先看 `tailscale serve status`，选用专门的唤醒节点以免覆盖原有 HTTPS 根路径。 [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve)

## 在 MatchDesk 使用

在已保存的远程电脑卡片点 **网络唤醒**，填写上一步 Serve 显示的完整主机名（例如 `relay.tailnet.ts.net`）、常在线设备的 Tailnet IPv4（用 `tailscale ip -4` 查看），以及配置内的目标名称（例如 `game-pc`）。iPhone/iPad 可复用 MatchDesk 内已经授权的 Tailnet，其他客户端使用系统 Tailscale。

客户端通过保存的 Tailnet IPv4 连接，用完整主机名校验证书。即使主机没有启用 MagicDNS，也能使用该连接方式。

界面显示「已发送唤醒包」代表助手成功交给局域网。等待主机上线后再打开桌面或游戏串流。首次用真实主机分别验证睡眠和关机，结果取决于网卡、固件及系统电源设置。
