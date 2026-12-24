FROM python:3.12-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    UV_SYSTEM_PYTHON=1 \
    UV_DEFAULT_INDEX=https://mirrors.aliyun.com/pypi/simple/ \
    UV_HTTP_TIMEOUT=600

WORKDIR /app

# Use the Aliyun APT mirror for system packages: libvulkan1 for the bundled ANGLE/EGL libs used
# by GLSL nodes, build-essential for the C/C++ compiler Triton needs at runtime to compile
# kernel launchers, and X11/OpenGL/glib libraries required by opencv-python (custom nodes
# such as VideoHelperSuite import cv2).
RUN sed -i 's|http://deb.debian.org|https://mirrors.aliyun.com|g' /etc/apt/sources.list.d/debian.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        libvulkan1 build-essential \
        libgl1 libglib2.0-0 libsm6 libxext6 libxrender1 \
        libxcb1 libx11-6 libxfixes3 libxi6 libxrandr2 \
        libxcursor1 libxinerama1 libxcomposite1 libxdamage1 libxtst6 \
        libfontconfig1 libfreetype6 libdbus-1-3 libegl1 \
        libxkbcommon0 libxkbcommon-x11-0 \
        libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-randr0 \
        libxcb-render-util0 libxcb-shape0 libxcb-xinerama0 libxcb-xkb1 \
    && rm -rf /var/lib/apt/lists/*

# Bootstrap uv from the Aliyun PyPI mirror; all project packages are managed by uv below.
RUN pip install --no-cache-dir -i https://mirrors.aliyun.com/pypi/simple/ uv

# Install PyTorch cu130 following docs/installation.md, using the Aliyun pytorch-wheels mirror.
# Pin to the latest +cu130 wheels there so newer plain PyPI builds are not picked instead.
RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v "torch==2.14.1+cu130" "torchvision==0.29.1+cu130" \
        --find-links https://mirrors.aliyun.com/pytorch-wheels/cu130/ \
    && echo "torch install took $(( $(date +%s) - start ))s"

COPY requirements.txt ./
# The workflow-templates media sub-packages total several hundred MB. Keep them in a separate
# layer so requirements.txt edits do not re-download them, and reuse uv's wheel cache across
# builds via a BuildKit cache mount instead of wiping it inside the layer.
RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v "comfyui-workflow-templates==0.11.138" \
    && echo "workflow-templates install took $(( $(date +%s) - start ))s"

RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v -r requirements.txt \
    && echo "requirements install took $(( $(date +%s) - start ))s"

COPY manager_requirements.txt ./
RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v -r manager_requirements.txt \
    && echo "manager requirements install took $(( $(date +%s) - start ))s"

# Keep system tools needed by custom nodes and ComfyUI-Manager in a late layer so future
# package changes do not invalidate the PyTorch and Python dependency layers above.
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
    && apt-get update \
    && apt-get install -y --no-install-recommends git ffmpeg

# Custom nodes are bind-mounted at runtime, so their Python dependencies are baked into the
# image here to survive image rebuilds and container recreation.
COPY custom_nodes_requirements.txt ./
RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v -r custom_nodes_requirements.txt \
    && echo "custom node requirements install took $(( $(date +%s) - start ))s"

# PyPI only ships sageattention 1.0.6, but KJNodes' MiniMax H3 memory-efficient patch needs the
# 2.2.0 sageattention.core API. This prebuilt wheel matches Python 3.12, torch 2.14.1+cu130 and
# carries sm_89/sm_120 kernels; custom_nodes are bind-mounted, so it must be baked into the image.
COPY wheels/sageattention-2.2.0-cp312-cp312-linux_x86_64.whl /tmp/
RUN --mount=type=cache,target=/root/.cache/uv \
    start=$(date +%s) \
    && uv pip install -v --no-deps --force-reinstall /tmp/sageattention-2.2.0-cp312-cp312-linux_x86_64.whl \
    && echo "sageattention install took $(( $(date +%s) - start ))s"

COPY . .

EXPOSE 8188

CMD ["python", "main.py", "--listen", "0.0.0.0", "--port", "8188", "--enable-manager", "--enable-assets", "--offline"]
