# 使用 Docker Compose 部署 ComfyUI

本文介绍如何基于本仓库源码，使用 Docker Compose 在 NVIDIA GPU 上本地部署 ComfyUI。镜像构建流程对应[手动安装文档](https://docs.comfy.org/zh/installation/manual_install)：Python 3.12 环境，通过 uv 安装 PyTorch cu130 与 `requirements.txt` 依赖，最后运行 `python main.py`。

## 前提条件

- 已安装 Docker Desktop（Windows）或 Docker Engine + Docker Compose v2（Linux）。
- NVIDIA GPU 及驱动：NVIDIA 20 系及以上需要支持 CUDA 13.0 的驱动。
- Windows：Docker Desktop 使用 WSL2 引擎并启用 GPU 支持。
- Linux：已安装 [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)。
- 预留数 GB 磁盘空间用于镜像和依赖（PyTorch cu130 及其 CUDA 运行库体积较大）。

## 部署文件说明

| 文件 | 说明 |
| --- | --- |
| `Dockerfile` | 基于 `python:3.12-slim-bookworm` 构建镜像，使用 uv 从阿里云镜像安装 PyTorch cu130 与项目依赖 |
| `custom_nodes_requirements.txt` | 自定义节点的公共 Python 依赖清单，构建时预装进镜像，避免容器重建后依赖丢失 |
| `wheels/` | 预编译的 Python wheel；目前存放与当前镜像 Python/Torch/CUDA 匹配的 SageAttention 2.2.0 wheel（PyPI 仅有 1.0.6，KJNodes 的 MiniMax H3 显存优化节点依赖 2.2.0 的 `sageattention.core`） |
| `docker-compose.yml` | 定义 `comfyui` 服务、GPU 资源申请、端口映射与数据目录挂载 |
| `.env.example` / `.env` | 环境变量模板 / 本地配置，当前用于设置宿主机端口 `COMFYUI_PORT` |
| `.dockerignore` | 构建时排除 `.git`、`models/`、`output/`、`.env` 等无关或体积较大的文件 |

## 快速开始

Windows PowerShell：

```powershell
Copy-Item .env.example .env
notepad .env   # 可选：修改 COMFYUI_PORT
docker compose build
docker compose up -d
docker compose logs -f comfyui
```

Linux / macOS：

```bash
cp .env.example .env
vi .env   # 可选：修改 COMFYUI_PORT
docker compose build
docker compose up -d
docker compose logs -f comfyui
```

启动完成后访问 `http://localhost:<COMFYUI_PORT>`，默认端口为 8188，即 <http://localhost:8188>。

首次构建会从阿里云镜像下载 PyTorch cu130 及相关依赖，需要一定时间和网络流量。

## 配置说明

### 端口

`docker-compose.yml` 中的端口映射为：

```yaml
ports:
  - "${COMFYUI_PORT:-8188}:8188"
```

- 宿主机端口取自项目根目录 `.env` 文件中的 `COMFYUI_PORT`，未设置时回退为 8188。
- 容器内监听端口固定为 8188（与 `Dockerfile` 中的 `--port 8188` 一致）。
- 修改 `.env` 后执行 `docker compose up -d` 即可生效，无需重建镜像。

### 数据目录挂载

以下目录以 bind mount 方式直接挂载项目本地目录：

| 宿主机目录 | 容器内路径 | 用途 |
| --- | --- | --- |
| `./models` | `/app/models` | 模型文件，常用子目录：`checkpoints`、`vae`、`loras`、`diffusion_models`、`text_encoders`、`clip`、`clip_vision`、`controlnet`、`upscale_models`、`embeddings` 等 |
| `./output` | `/app/output` | 生成的图片、视频等输出文件 |
| `./input` | `/app/input` | 上传的输入文件 |
| `./custom_nodes` | `/app/custom_nodes` | 自定义节点 |
| `./user` | `/app/user` | 数据库、用户设置等持久化数据，首次启动时自动创建 |

`temp`、`previews` 属于临时数据，保留在容器内不持久化。

### 外部模型路径

如需通过 `extra_model_paths.yaml` 共享宿主机其他位置的模型：

1. 复制示例文件：`cp extra_model_paths.yaml.example extra_model_paths.yaml`（Windows 使用 `Copy-Item`），并按需修改其中的路径（`base_path` 等应指向容器内可访问的路径，例如已挂载到容器的目录）。
2. 在 `docker-compose.yml` 的 `volumes` 中取消下面一行的注释：

   ```yaml
   - ./extra_model_paths.yaml:/app/extra_model_paths.yaml:ro
   ```

3. 执行 `docker compose up -d` 重启服务。

注意：宿主机上 `extra_model_paths.yaml` 文件必须先存在再启动 Compose，否则 Docker 会把不存在的挂载源创建成同名目录。若已误创建，删除该目录并创建同名文件后重新启动即可。

### 自定义启动参数

`Dockerfile` 默认启动命令为：

```text
python main.py --listen 0.0.0.0 --port 8188
```

如需追加参数（例如启用 ComfyUI-Manager），可在 `docker-compose.yml` 的 `comfyui` 服务下添加 `command` 覆盖默认命令：

```yaml
command: ["python", "main.py", "--listen", "0.0.0.0", "--port", "8188", "--enable-manager"]
```

## 常用运维命令

```powershell
docker compose ps                     # 查看容器状态
docker compose logs -f comfyui        # 查看实时日志
docker compose restart comfyui        # 重启服务
docker compose down                   # 停止并移除容器（挂载的数据目录保留）
docker compose exec comfyui bash      # 进入容器
```

更新代码后重新构建并启动：

```powershell
git pull
docker compose up -d --build
```

## 验证部署

检查容器内的 PyTorch 版本与 GPU 是否可用：

```powershell
docker compose exec comfyui python -c "import torch; print(torch.__version__, torch.cuda.is_available(), torch.cuda.get_device_name(0))"
```

正常输出应满足：版本号以 `+cu130` 结尾，`torch.cuda.is_available()` 为 `True`，并显示 GPU 型号（例如 `NVIDIA GeForce RTX 3060`）。

检查服务与系统状态：

```powershell
Invoke-RestMethod http://localhost:8188/system_stats
```

```bash
curl http://localhost:8188/system_stats
```

返回的 JSON 中应包含 GPU 设备信息；浏览器可打开 `http://localhost:8188` 使用 Web 界面。

## 镜像构建说明

- 基础镜像使用 `python:3.12-slim-bookworm`，与手动安装文档的 Python 3.12 步骤直接对应。
- Python 包由 `uv` 管理：通过阿里云 PyPI 镜像（`https://mirrors.aliyun.com/pypi/simple/`）引导安装 uv 并安装 `requirements.txt`；PyTorch cu130 通过 `uv pip install "torch==2.14.1+cu130" "torchvision==0.29.1+cu130" --find-links https://mirrors.aliyun.com/pytorch-wheels/cu130/` 从阿里云 pytorch-wheels 镜像安装。
- 固定 `torch` / `torchvision` 版本是为了确保选中 `+cu130` wheel：阿里云 PyPI 上的普通 `torch` 版本可能比 pytorch-wheels 镜像同步的 `+cu130` 版本更新，不固定版本会优先解析到普通版本。ComfyUI 核心不依赖 `torchaudio`，因此不再安装。`UV_HTTP_TIMEOUT=600` 用于避免下载大体积 wheel 时因默认 30 秒超时失败；如需升级 PyTorch，请同步修改 `Dockerfile` 中的版本号。
- 阿里云 PyPI 镜像个别固定版本会滞后于上游（目前为 `comfyui-workflow-templates==0.11.138` 及其部分媒体子包），因此仅该包在安装时额外使用清华镜像与官方 PyPI 作为回退源（`--index-strategy unsafe-best-match`），其余依赖仍全部来自阿里云镜像。待阿里云同步后，可去掉该单独安装步骤。
- 各安装步骤通过 BuildKit cache mount 复用 `/root/.cache/uv` 中的 wheel 缓存，依赖层按变更频率排列（PyTorch → 核心依赖 → Manager → 系统工具 → 自定义节点依赖）；`COPY . .` 位于所有依赖层之后，仅修改源码不会重装依赖，修改靠后的依赖层也不会触发 PyTorch 重新下载。
- CUDA 用户态库由 PyTorch cu130 wheel 自带的 `nvidia-*` 包提供，容器运行时只需要 NVIDIA Container Toolkit 注入宿主机驱动，无需额外使用 CUDA 基础镜像。
- 镜像额外安装了 `libvulkan1`（供 GLSL 节点使用的 ANGLE/EGL 库加载）与 `build-essential`（Triton 运行时需要 C/C++ 编译器即时编译 kernel launcher），这两类系统包在开头 apt 步骤中安装，安装前先将镜像内 APT 源切换为阿里云镜像（`https://mirrors.aliyun.com/debian`、`https://mirrors.aliyun.com/debian-security`）；`git`（ComfyUI-Manager 更新/克隆节点及 pip git 安装需要）与 `ffmpeg`（VideoHelperSuite、CodecOPSD 等视频节点需要）放在核心 Python 依赖之后的独立 apt 层，并使用 cache mount 复用 `.deb` 缓存。
- `custom_nodes` 目录不进入镜像（被 `.dockerignore` 排除，运行时通过 bind mount 挂载），因此自定义节点的 Python 依赖由 `custom_nodes_requirements.txt` 在构建时预装进镜像；若服务器新增自定义节点并缺少依赖，把对应包加入该文件后重新构建即可。
- SageAttention 2.2.0 未发布到 PyPI，`wheels/sageattention-2.2.0-cp312-cp312-linux_x86_64.whl` 是针对本镜像环境（Python 3.12、`torch 2.14.1+cu130`、Debian bookworm、含 sm_89/sm_120 kernel）的预编译 wheel，在自定义节点依赖之后以 `--no-deps --force-reinstall` 安装；升级 Python 或 PyTorch 版本时需同步更换匹配的 wheel，否则会因扩展 ABI 或架构不匹配导致 `sageattention.core` 导入失败。
- 源码打包进镜像，因此修改源码或 `requirements.txt` 后需要重新执行 `docker compose build`。

### 为什么使用 `python:3.12-slim-bookworm` 而不是 `pytorch/pytorch` 镜像

- 本项目所有 Python 包（含 PyTorch cu130）由 uv 从阿里云镜像安装。`pytorch/pytorch` 镜像已预装特定版本的 torch/CUDA，继续用 uv 安装会重复下载数 GB；不安装则会绕过 uv 与阿里云源，且 torch 版本绑定到镜像 tag。
- PyTorch cu130 pip wheel 自带 CUDA 用户态库，运行时由 NVIDIA Container Toolkit 注入宿主机驱动即可，不需要预装 CUDA 的基础镜像。
- `python:3.12-slim-bookworm` 镜像更小、依赖来源可控，避免拉取 Docker Hub 上数 GB 的 pytorch 基础镜像。
- 仅在需要完全离线构建或预装 torch 的场景下，才有必要改用 `pytorch/pytorch` 的 cu13 runtime 镜像并跳过 uv 安装 torch 的步骤。

## 常见问题

### `torch.cuda.is_available()` 返回 False

- 确认宿主机 `nvidia-smi` 正常且驱动版本满足要求。
- Windows 确认 Docker Desktop 使用 WSL2 引擎并已启用 GPU 支持；Linux 确认已安装 NVIDIA Container Toolkit。
- 确认启动日志中出现 `Device: cuda:0 ...` 字样。

### 端口被占用或需要修改端口

修改 `.env` 中的 `COMFYUI_PORT`（例如改为 `18188`），然后执行 `docker compose up -d`，访问 `http://localhost:18188`。可用 `docker compose config` 查看解析后的端口映射。

### 修改 Dockerfile 后重新构建很慢，之前下载过的包又下载

- Docker 层缓存按指令链匹配：修改 Dockerfile 中某条指令后，该指令及**之后所有层**都会失效。此前 `git`/`ffmpeg` 被加在开头 apt 层，导致 PyTorch、requirements 等所有下游层一起重建；现在这两个系统包已移到核心 Python 依赖之后的独立层，后续增删自定义节点依赖只重建末尾几层。
- `uv` 的下载缓存依赖 BuildKit 的 `--mount=type=cache` 才能跨构建复用：确认构建日志是 BuildKit 格式（`[+] Building ...`），不要用 `--no-cache`；执行过 `docker builder prune`、Docker Desktop 清理构建缓存、切换 Docker 守护进程或换机器构建都会使缓存失效。
- apt 下载的 `.deb` 由系统工具层的 cache mount 缓存；之前开头的 apt 层没有缓存挂载，该层失效时 apt 包会重新下载。
- 修改 `.env`、`docker-compose.yml` 或源码文件不会触发依赖层重建，只有 Dockerfile 指令和被 `COPY` 的文件（如 `requirements.txt`、`custom_nodes_requirements.txt`）内容变化才会。
- 如果本机已经有改动前构建好的镜像，又不想重新下载 PyTorch，可基于旧镜像做一次临时增量构建（新建一个 `FROM comfyui:local` 的临时 Dockerfile，只追加新增的 apt 安装与 `uv pip install -r custom_nodes_requirements.txt`），完成后 `docker compose up -d --no-build` 即可。

### 首次构建耗时较长或磁盘占用较大

首次构建需下载 PyTorch cu130、CUDA 运行库及项目依赖，体积数 GB，且会占用 Docker Desktop 虚拟磁盘空间，请确保网络畅通并预留磁盘空间。

### Windows 下加载模型较慢

项目目录位于宿主机磁盘（如 D 盘），Docker Desktop 通过 WSL2 挂载访问，读取大模型文件可能比容器内部存储慢。如性能敏感，可将模型放到其他已挂载的目录或改用 Docker 命名卷。

### 启动时报 GLSL / ANGLE / EGL 相关错误

在 `Dockerfile` 的 `apt-get install` 行中补充缺少的运行库（如 `libegl1`），然后重新执行 `docker compose build` 并启动。

### 运行工作流时报 `Failed to find C compiler. Please specify via CC environment variable or set triton.knobs.build.impl.`

Triton 在运行时需要用系统 C/C++ 编译器编译 kernel launcher，而镜像缺少 `gcc`/`g++`。当前 `Dockerfile` 已通过 APT（阿里云源）安装 `build-essential`，重新执行 `docker compose build` 并 `docker compose up -d` 即可（若系统包所在层发生改动，首次重建会重新构建后续依赖层，之后依赖层可复用缓存）。若不想重建镜像，可临时在运行中的容器内安装（容器重建后会丢失，仅用于应急）：

```powershell
docker compose exec -u root comfyui sh -c "sed -i 's|http://deb.debian.org|https://mirrors.aliyun.com|g' /etc/apt/sources.list.d/debian.sources && apt-get update && apt-get install -y --no-install-recommends build-essential && rm -rf /var/lib/apt/lists/*"
```
