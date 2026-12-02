# Requirements
- zig 0.17.1

# Build
```sh
git clone https://github.com/sloweax/cwrun
cd cwrun
zig build
# [copy ./zig-out/bin/cwrun to somewhere in PATH]
```

# Example
```sh
cwrun --rm -it --xorg --pulse --device /dev/dri -- alpine:latest
> apk update
> apk add firefox fontconfig font-dejavu font-liberation pulseaudio
> fc-cache -f -v
> firefox
```

# Usage
```
usage: cwrun [OPTIONS] [--] [IMAGE] [IMAGE_OPTIONS]

OPTIONS:
  --help            shows this message and exits
  --evdev name      add input device by its name. (get available names at /proc/bus/input/devices)
  --home src[:dst]  sets HOME environment and mounts src to dst. dst defaults to /root
  --pulse           sets pulseaudio configuration
  --ssh-agent       sets ssh agent configuration
  --wayland         sets wayland configuration
  --xorg            sets xorg configuration

  any other unhandled options are passed through

ENVIRON:
  RUN  defaults to "podman run"
```
