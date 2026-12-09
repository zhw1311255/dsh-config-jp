# 插件市场与索引源

本文件说明 DSH「发现 → 添加索引源」的机制、本仓库的索引文件，以及把仓库从私有转公开后要做的事。

## 机制

DSH 的市场读取一个 JSON 索引，按其中的 `source` 拉取插件。字段形状（与官方 purge 的索引一致）：

```json
{
  "format": 1,
  "title": { "en": "...", "zh": "..." },
  "description": { "en": "...", "zh": "..." },
  "plugins": [
    {
      "name": "dsh-exec",
      "title": { "en": "dsh-exec", "zh": "dsh-exec 执行层" },
      "description": { "en": "...", "zh": "..." },
      "author": "zhw1311255",
      "homepage": "https://github.com/zhw1311255/dsh-config-jp#readme",
      "repository": { "url": "https://github.com/zhw1311255/dsh-exec" },
      "icon": "data:image/png;base64,...",
      "versions": [
        {
          "version": "0.6.1",
          "publishTimestamp": 1796656429,
          "source": {
            "type": "git",
            "url": "https://github.com/zhw1311255/dsh-exec",
            "commit": "4f2f9ee4fdf3e8c0a39ad2684a7003ec1b1153c4"
          },
          "engines": { "dsh": ">=0.2.1-rc.1 <0.3.0" }
        }
      ]
    }
  ]
}
```

### 两条硬约束（实测得出）

1. **`source.type` 必须是 `git`**，并给出 `url` + `commit`。
   官方 purge 的索引里三个插件全是 git 源，没有 `tarball` 先例；
   写成 `tarball` 时市场不认，插件不会出现。
2. **包必须在仓库根目录**。所以本插件单独建了 `zhw1311255/dsh-exec`，
   把 `index.js`、`lib/`、`bin/`、`payload/`、`package.json`、`cordis.patch.yml` 放在根目录。

## 当前状态：私有仓库，索引不可用

| 项 | 状态 |
|---|---|
| `index.json`（仓库根目录） | 已就位，`source.type = git` |
| GitHub Pages | **不可用**（私有仓库的 Pages 需要付费计划） |
| 索引地址 `https://zhw1311255.github.io/dsh-config-jp/index.json` | 返回 404 |
| 界面「发现 → 添加索引源」 | 目前走不通 |

私有期间请用另外两条路径：[INSTALLATION.md](INSTALLATION.md) 的「方式一（添加插件填 tgz）」或「方式三（社区安装器）」。

## 转公开后的启用步骤

```bash
# 1) 确认根目录有 .nojekyll（否则 Jekyll 处理仓库文件会导致构建失败）
ls -a | grep nojekyll || touch .nojekyll

# 2) 打开 Pages：Settings → Pages → Source: Deploy from a branch → main / (root)
#    或用 API：
gh api -X POST repos/zhw1311255/dsh-config-jp/pages \
  -f "source[branch]=main" -f "source[path]=/"

# 3) 等构建（首次约 1-2 分钟），然后验证
curl -s -o /dev/null -w '%{http_code}\n' \
  https://zhw1311255.github.io/dsh-config-jp/index.json   # 期望 200
```

验证通过后，把索引地址填进 DSH：设置 → 插件 → 发现 → 添加索引源。
若没有「发现」入口，先到「插件 → 实验性插件 → 更多」启用「自定义插件市场」。

## 发版时索引要同步的三处

| 位置 | 要改什么 |
|---|---|
| 插件仓库 `dsh-exec` | `package.json` 的 `version`，然后 commit（索引要写新的 `commit`） |
| 本仓库 `index.json` | `versions[0].version`、`source.commit`、`publishTimestamp` |
| 本仓库 `install.sh` / `install-client.ps1` | `TAG`、`EXEC_NAME`、`EXEC_SHA`（单一事实源） |

`install.sh` 里的常量是唯一事实源：`get.sh` / `get.ps1` / `install-client.ps1` 都从它读取，
所以只改一处即可，不必逐个脚本对齐。

## 常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| 索引源添加后列表为空 | `index.json` 结构不符（`format` 缺失、`plugins` 不是数组） | 对照上面的字段形状 |
| 列表有卡片但点安装失败 | `source.type` 不是 `git`，或 `commit` 不存在 | 改成 git 源并核对 commit |
| `ERR_PNPM_FETCH_404` 且路径含 `github.com/…/yaml` | DSH 在向 GitHub 查 npm 依赖 | 「添加插件」里把「安装源」改成 npm 官方源 |
| 索引 404 | 仓库私有 / Pages 未开启 / `.nojekyll` 缺失 | 见上一节 |
