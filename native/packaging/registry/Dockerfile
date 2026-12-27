# Build context contains only the generated Linux ARM64 assembly and HTTP config.
FROM debian:bookworm-slim AS link
RUN apt-get update && apt-get install -y --no-install-recommends binutils
COPY linux.s /tmp/registry.s
RUN as /tmp/registry.s -o /tmp/registry.o && ld -static -e _start /tmp/registry.o -o /registry

FROM httpd:2.4-bookworm AS server
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates openssl && rm -rf /var/lib/apt/lists/*
COPY --from=link /registry /opt/moil/registry
COPY httpd.conf /usr/local/apache2/conf/httpd.conf
ENV MOIL_REGISTRY_ROOT=/mnt/registry
ENV MOIL_PUBLISHERS=""
EXPOSE 8080
USER 10001:10001
ENTRYPOINT ["/usr/local/apache2/bin/httpd","-DFOREGROUND"]

FROM server AS lambda
COPY --from=public.ecr.aws/awsguru/aws-lambda-adapter:1.1.0 /lambda-adapter /opt/extensions/lambda-adapter
ENV AWS_LWA_PORT=8080 AWS_LWA_READINESS_CHECK_PATH=/registry/v1/index
