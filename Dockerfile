FROM python:3.12-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    UV_SYSTEM_PYTHON=1 \
    UV_DEFAULT_INDEX=https://mirrors.aliyun.com/pypi/simple/ \
    UV_HTTP_TIMEOUT=600

WORKDIR /app

# Use the Aliyun APT mirror for system packages: libvulkan1 for the bundled ANGLE/EGL libs used
# by GLSL nodes, and build-essential for the C/C++ compiler Triton needs at runtime to compile
# kernel launchers (otherwise workflows fail with "Failed to find C compiler").
RUN sed -i 's|http://deb.debian.org|https://mirrors.aliyun.com|g' /etc/apt/sources.list.d/debian.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends libvulkan1 build-essential \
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

COPY . .

EXPOSE 8188

CMD ["python", "main.py", "--listen", "0.0.0.0", "--port", "8188"]
