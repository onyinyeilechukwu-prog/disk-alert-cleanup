FROM python:3.12-slim
ARG BUILD_NUMBER
RUN echo "build $BUILD_NUMBER" && head -c 100M /dev/urandom > /sample-data.bin
USER nobody
