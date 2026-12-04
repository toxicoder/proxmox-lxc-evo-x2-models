# syntax=docker/dockerfile:1
# Multi-purpose Dockerfile for EVO-X2 Strix Halo llama.cpp images
# Build with:
#   docker build --build-arg MODEL_REPO=unsloth/Qwen3.6-35B-A3B-GGUF --build-arg QUANT=UD-Q4_K_XL -t evo-x2-llama:qwen ...

ARG UBUNTU_VERSION=24.04
FROM ubuntu:${UBUNTU_VERSION}

ENV DEBIAN_FRONTEND=noninteractive \
    ROCM_PATH=/opt/rocm \
    PATH=/opt/rocm/bin:/opt/rocm/hip/bin:$PATH \
    HSA_OVERRIDE_GFX_VERSION=11.5.1 \
    GPU_TARGETS=gfx1151

# Base + build deps
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential cmake ninja-build git wget curl ca-certificates \
    libcurl4-openssl-dev pkg-config \
    python3 python3-pip python3-venv \
    && rm -rf /var/lib/apt/lists/*

# ROCm userspace (latest stable that supports gfx1151)
RUN curl -fsSL https://repo.radeon.com/rocm/rocm.gpg.key | gpg --dearmor -o /etc/apt/keyrings/rocm.gpg && \
    echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] https://repo.radeon.com/rocm/apt/latest noble main" > /etc/apt/sources.list.d/rocm.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends rocm-hip-sdk rocm-smi rocminfo && \
    rm -rf /var/lib/apt/lists/*

# Build llama.cpp with HIP for gfx1151
WORKDIR /opt
RUN git clone --depth 1 https://github.com/ggml-org/llama.cpp.git && \
    cd llama.cpp && \
    cmake -B build -G Ninja \
      -DGGML_HIP=ON \
      -DGPU_TARGETS=gfx1151 \
      -DGGML_HIP_ROCWMMA_FATTN=ON \
      -DGGML_HIP_NO_VMM=ON \
      -DCMAKE_BUILD_TYPE=Release \
      -DLLAMA_CURL=ON && \
    cmake --build build --config Release -j$(nproc) --target llama-server && \
    cp build/bin/llama-server /usr/local/bin/ && \
    rm -rf /opt/llama.cpp

# Model download helper
RUN pip3 install --break-system-packages huggingface_hub

ARG MODEL_REPO
ARG QUANT=UD-Q4_K_XL

ENV MODEL_REPO=${MODEL_REPO} \
    QUANT=${QUANT} \
    MODEL_PATH=/models

WORKDIR /models

# Optional: bake the model into the image (makes large images, best for published tags)
RUN if [ -n "$MODEL_REPO" ]; then \
      python3 -c "from huggingface_hub import hf_hub_download, list_repo_files; \
      import os; \
      repo='$MODEL_REPO'; quant='$QUANT'; \
      files = list_repo_files(repo); \
      target = [f for f in files if quant in f and f.endswith('.gguf')]; \
      assert target, f'No GGUF matching {quant} in {repo}'; \
      hf_hub_download(repo_id=repo, filename=target[0], local_dir='/models', local_dir_use_symlinks=False)"; \
    fi

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8080

ENTRYPOINT ["/entrypoint.sh"]
CMD ["--host", "0.0.0.0", "--port", "8080"]
