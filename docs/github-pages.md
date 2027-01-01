# GitHub Pages 静态站点草案

当前仓库只提供本地离线单文件演示（`python tools/offline.py` → `_build/MoonAlign.html`），**尚未启用自动部署，也没有已上线的在线演示链接**。

## 本地构建静态站点

```sh
python tools/pages.py
```

脚本复用 `tools/offline.py` 和 `tools/preview.html`，把自包含页面写入 `_build/site/index.html`，同时生成 `_build/site/.nojekyll`。构建会检查项目 `LICENSE`、`THIRD_PARTY.md` 以及当前 MoonBit Core 的 `LICENSE`、`NOTICE`，缺少任一文件或缺少必要声明标记都会失败。页面不引用 CDN、远程字体或外部接口。

## 部署配置草案（未启用）

需要发布时，可在仓库根目录新增 `.github/workflows/pages.yml`（本仓库当前不创建该文件）：

```yaml
name: Deploy MoonAlign static demo
on:
  workflow_dispatch:
permissions:
  contents: read
  pages: write
  id-token: write
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: '3.12'
      - uses: actions/setup-node@v4
        with:
          node-version: '22'
      - name: Install MoonBit stable
        run: |
          curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash
          echo "$HOME/.moon/bin" >> "$GITHUB_PATH"
      - run: python tools/pages.py
      - uses: actions/upload-pages-artifact@v3
        with:
          path: _build/site
  deploy:
    needs: build
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    runs-on: ubuntu-latest
    steps:
      - id: deployment
        uses: actions/deploy-pages@v4
```

部署前应在本地确认：`python tools/pages.py` 成功、`_build/site/index.html` 许可声明完整、浏览器端到端测试通过。该草案不在当前工作树启用，也不代表站点已经上线。
