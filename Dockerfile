# syntax=docker/dockerfile:1
FROM golang:1.24 AS go-builder

WORKDIR /go/src/app

# RTL-SDR Blog V4 (R828D) is NOT supported by stock Osmocom rtl-sdr; it needs
# the rtl-sdr-blog fork (VCO power reference + 28.8 MHz LO via EEPROM detect).
# Pinned to the commit verified to support the V4 dongle. The fork is a drop-in
# for Osmocom rtl-sdr, so rtl_tcp SIGTERM behavior (relied on by
# process_manager.py) is unchanged.
ARG RTL_SDR_REPO=https://github.com/rtlsdrblog/rtl-sdr-blog.git
ARG RTL_SDR_COMMIT=81c394da3c97542734d16899d8b34c2fb62d76ba

RUN go install github.com/bemasher/rtlamr@v0.9.5 \
    && apt-get update \
    && apt-get install -y libusb-1.0-0-dev build-essential git cmake \
    && git clone ${RTL_SDR_REPO} rtl-sdr \
    && cd rtl-sdr \
    && git checkout ${RTL_SDR_COMMIT} \
    && mkdir build && cd build \
    && cmake .. -DDETACH_KERNEL_DRIVER=ON -DENABLE_ZEROCOPY=ON -Wno-dev \
    && make \
    && make install

FROM python:3.14-slim

ARG BUILD_VERSION
ARG BUILD_ARCH

ENV VIRTUAL_ENV=/opt/venv
RUN python3 -m venv $VIRTUAL_ENV
ENV PATH="$VIRTUAL_ENV/bin:$PATH"

COPY --from=go-builder /usr/local/lib/librtl* /lib/
COPY --from=go-builder /go/bin/rtlamr* /usr/bin/
COPY --from=go-builder /usr/local/bin/rtl* /usr/bin/
COPY requirements.txt /tmp
COPY ./app/ $VIRTUAL_ENV/app/

RUN apt-get update \
    && apt-get install -o Dpkg::Options::="--force-confnew" -y \
      libusb-1.0-0 \
      coreutils \
    && apt-get --purge autoremove -y \
    && apt-get clean \
    && find /var/lib/apt/lists/ -type f -delete \
    && pip install -r /tmp/requirements.txt \
    && rm -rf /usr/share/doc /tmp/requirements.txt

LABEL \
    io.hass.version="${BUILD_VERSION}" \
    io.hass.type="addon" \
    io.hass.arch="${BUILD_ARCH}"

STOPSIGNAL SIGTERM

ENTRYPOINT ["python", "/opt/venv/app/rtlamr2mqtt.py"]
