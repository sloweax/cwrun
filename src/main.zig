const std = @import("std");
const Io = std.Io;

const root = @import("cwrun");

pub const Devices = struct {
    a: std.mem.Allocator,
    items: std.ArrayList(root.Device),

    pub fn init(a: std.mem.Allocator) !Devices {
        return .{
            .a = a,
            .items = .empty,
        };
    }

    pub fn deinit(self: *Devices) void {
        self.items.deinit(self.a);
    }

    fn addCheck(self: *Devices, v: root.Device) !bool {
        for (self.items.items) |item| {
            if (v.eql(item)) return false;
        }
        try self.items.append(self.a, v);
        return true;
    }

    pub fn add(self: *Devices, v: root.Device, args: *List) !void {
        if (try self.addCheck(v)) try args.appendPrint("--device={f}", .{v});
    }
};

pub const Volumes = struct {
    a: std.mem.Allocator,
    items: std.ArrayList(root.Volume),

    pub fn init(a: std.mem.Allocator) !Volumes {
        return .{
            .a = a,
            .items = .empty,
        };
    }

    pub fn deinit(self: *Volumes) void {
        self.items.deinit(self.a);
    }

    fn addCheck(self: *Volumes, v: root.Volume) !bool {
        for (self.items.items) |item| {
            if (v.eql(item)) return false;
        }
        try self.items.append(self.a, v);
        return true;
    }

    pub fn add(self: *Volumes, v: root.Volume, args: *List) !void {
        if (try self.addCheck(v)) try args.appendPrint("--volume={f}", .{v});
    }
};

pub const Environment = struct {
    a: std.mem.Allocator,
    map: std.process.Environ.Map,

    pub fn init(a: std.mem.Allocator) Environment {
        return .{
            .a = a,
            .map = .init(a),
        };
    }

    pub fn deinit(self: *Environment) void {
        self.map.deinit();
    }

    pub fn add(self: *Environment, key: []const u8, val: []const u8, args: *List) !void {
        if (self.map.get(key)) |v| {
            if (std.mem.eql(u8, v, val)) return;
        }
        try self.map.put(key, val);
        try args.appendPrint("--env={s}={s}", .{ key, val });
    }

    pub fn get(self: *Environment, key: []const u8) ?[]const u8 {
        return self.map.get(key);
    }
};

pub const List = struct {
    a: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    items: std.ArrayList([]const u8),

    pub fn init(a: std.mem.Allocator) List {
        return .{
            .arena = .init(a),
            .a = a,
            .items = .empty,
        };
    }

    pub fn deinit(self: *List) void {
        self.items.deinit(self.a);
        self.arena.deinit();
    }

    pub fn append(self: *List, val: []const u8) !void {
        try self.items.append(self.a, val);
    }

    pub fn appendPrint(self: *List, comptime format: []const u8, args: anytype) !void {
        try self.items.append(self.a, try self.arena.allocator().print(format, args));
    }
};

pub fn main(init: std.process.Init) !u8 {
    const a = init.gpa;
    const io = init.io;

    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();

    var stdout_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr_buf: [4096]u8 = undefined;
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    var args_it = init.minimal.args.iterate();

    var environ = Environment.init(a);
    defer environ.deinit();

    var volumes = try Volumes.init(a);
    defer volumes.deinit();

    var devices = try Devices.init(a);
    defer devices.deinit();

    var args = List.init(a);
    defer args.deinit();

    const progname = args_it.next() orelse "cwrun";

    {
        var it = root.StringIterator.init(a, init.environ_map.get("RUN") orelse "podman run");
        defer it.deinit();
        while (try it.next()) |arg| try args.append(try arena.allocator().dupe(u8, arg));
    }

    while (args_it.next()) |item| {
        const Flags = enum {
            @"--",
            @"--help",
            @"--pulse",
            @"--wayland",
            @"--xorg",
            @"--ssh-agent",
        };

        const Options = enum {
            @"--home",
            @"--evdev",
        };

        const flags = std.StaticStringMap(Flags).initEnum();
        const options = std.StaticStringMap(Options).initEnum();

        if (flags.get(item)) |flag| switch (flag) {
            .@"--ssh-agent" => {
                const path = init.environ_map.get("SSH_AUTH_SOCK") orelse continue;
                std.Io.Dir.accessAbsolute(io, path, .{ .read = true }) catch continue;

                try environ.add("SSH_AUTH_SOCK", path, &args);
                try volumes.add(.{ .src = path, .dst = path, .opt = .ro }, &args);
            },
            .@"--wayland" => {
                const path = try arena.allocator().print(
                    "{s}/{s}",
                    .{
                        init.environ_map.get("XDG_RUNTIME_DIR") orelse continue,
                        init.environ_map.get("WAYLAND_DISPLAY") orelse continue,
                    },
                );
                std.Io.Dir.accessAbsolute(io, path, .{ .read = true }) catch continue;

                try environ.add("XDG_RUNTIME_DIR", init.environ_map.get("XDG_RUNTIME_DIR").?, &args);
                try environ.add("WAYLAND_DISPLAY", init.environ_map.get("WAYLAND_DISPLAY").?, &args);
                try volumes.add(.{ .src = path, .dst = path, .opt = .ro }, &args);
            },
            .@"--xorg" => {
                var split = std.mem.splitAny(u8, init.environ_map.get("DISPLAY") orelse continue, ":");
                _ = split.next() orelse return error.InvalidX11Display;
                const display = split.next() orelse return error.InvalidX11Display;
                if (split.next() != null) return error.InvalidX11Display;
                const path = try arena.allocator().print("/tmp/.X11-unix/X{d}", .{
                    std.fmt.parseInt(usize, display, 10) catch return error.InvalidX11Display,
                });
                std.Io.Dir.accessAbsolute(io, path, .{ .read = true }) catch continue;

                try environ.add("DISPLAY", init.environ_map.get("DISPLAY").?, &args);
                try volumes.add(.{ .src = path, .dst = path, .opt = .ro }, &args);
            },
            .@"--pulse" => {
                const path = blk: {
                    if (init.environ_map.get("PULSE_RUNTIME_PATH")) |v| {
                        break :blk v;
                    }
                    if (init.environ_map.get("XDG_RUNTIME_DIR")) |v| {
                        break :blk try arena.allocator().print("{s}/pulse", .{v});
                    }
                    continue;
                };
                std.Io.Dir.accessAbsolute(io, path, .{ .read = true }) catch continue;

                try environ.add("PULSE_RUNTIME_PATH", path, &args);
                try volumes.add(.{ .src = path, .dst = path, .opt = .ro }, &args);
            },
            .@"--help" => {
                try stdout.interface.print(
                    \\usage: {s} [OPTIONS] [--] [IMAGE] [IMAGE_OPTIONS]
                    \\
                    \\OPTIONS:
                    \\  --help            shows this message and exits
                    \\  --evdev name      add input device by its name. (get available names at /proc/bus/input/devices)
                    \\  --home src[:dst]  sets HOME environment and mounts src to dst. dst defaults to /root
                    \\  --pulse           sets pulseaudio configuration
                    \\  --ssh-agent       sets ssh agent configuration
                    \\  --wayland         sets wayland configuration
                    \\  --xorg            sets xorg configuration
                    \\
                    \\  any other unhandled options are passed through
                    \\
                    \\ENVIRON:
                    \\  RUN  defaults to "podman run"
                    \\
                ,
                    .{progname},
                );
                try stdout.flush();
                return 0;
            },
            .@"--" => {
                while (args_it.next()) |arg| try args.append(arg);
                break;
            },
        } else if (std.mem.startsWith(u8, item, "--")) {
            const optsplit = std.mem.findScalar(u8, item, '=') orelse item.len;
            const option = item[0..optsplit];

            const opt = blk: {
                const tmp = options.get(option);
                if (tmp) |v| break :blk v;
                try args.append(item);
                continue;
            };

            const value = blk: {
                if (item.len == option.len) {
                    const next = args_it.next();
                    if (next) |v| break :blk v;
                    try stderr.interface.print("option {s} requires an argument\n", .{option});
                    try stderr.interface.flush();
                    return 1;
                }
                break :blk item[optsplit + 1 ..];
            };

            switch (opt) {
                .@"--home" => {
                    var split = std.mem.splitScalar(u8, value, ':');
                    const src = split.next().?;
                    const dst = split.next() orelse "/root";

                    try environ.add("HOME", dst, &args);
                    try volumes.add(.{ .src = src, .dst = dst, .opt = .rw }, &args);
                },
                .@"--evdev" => {
                    var file = try std.Io.Dir.openFileAbsolute(io, "/proc/bus/input/devices", .{ .mode = .read_only });
                    defer file.close(io);

                    var buf: [4096]u8 = undefined;
                    var r = file.reader(io, &buf);

                    var allocating = std.Io.Writer.Allocating.init(a);
                    defer allocating.deinit();

                    while (true) {
                        r.interface.fillMore() catch |err| switch (err) {
                            error.EndOfStream => break,
                            else => return err,
                        };
                        try r.interface.streamExact(&allocating.writer, r.interface.bufferedLen());
                    }

                    const data = try allocating.toOwnedSlice();
                    defer a.free(data);

                    var it = std.mem.tokenizeSequence(u8, data, "\n\n");
                    while (it.next()) |device| {
                        const name = blk: {
                            var dev_it = std.mem.splitScalar(u8, device, '\n');
                            while (dev_it.next()) |line| {
                                if (std.mem.startsWith(u8, line, "N: Name=")) break :blk std.mem.trim(u8, line[8..], "\"");
                            }
                            continue;
                        };

                        const handlers = blk: {
                            var dev_it = std.mem.splitScalar(u8, device, '\n');
                            while (dev_it.next()) |line| {
                                if (std.mem.startsWith(u8, line, "H: Handlers=")) break :blk line[12..];
                            }
                            continue;
                        };

                        if (!std.mem.eql(u8, name, value)) continue;

                        var handlers_it = std.mem.tokenizeScalar(u8, handlers, ' ');
                        while (handlers_it.next()) |handler| {
                            const path = try arena.allocator().print("/dev/input/{s}", .{handler});
                            std.Io.Dir.accessAbsolute(io, path, .{ .read = true }) catch continue;

                            try devices.add(.{ .src = path, .dst = path, .r = true, .w = true, .m = true }, &args);
                        }
                    }

                    // while (try r.interface.takeDelimiter('\n')) |line| {
                    //     std.log.debug("{s}", .{line});
                    // }

                    // var dir = try std.Io.Dir.openDirAbsolute(io, "/dev/input", .{ .iterate = true });
                    // defer dir.close(io);

                    // var it = dir.iterate();
                    // while (try it.next(io)) |entry| {
                    //     if (!std.mem.startsWith(u8, entry.name, "event")) continue;

                    //     const path = try a.dupeSentinel(u8, entry.name, 0);
                    //     defer a.free(path);

                    //     const fd = c.openat(dir.handle, path, c.O_RDONLY);
                    //     if (fd == -1) continue;
                    //     defer _ = c.close(fd);

                    //     var buf: [256]u8 = undefined;
                    //     const c_ptr = @as([*c]u8, &buf);
                    //     buf[buf.len - 1] = 0;
                    //     if (c.ioctl(fd, c.EVIOCGNAME(buf.len), c_ptr) == -1) continue;
                    //     const name = std.mem.span(c_ptr);

                    //     if (!std.mem.eql(u8, value, name)) continue;

                    //     const tmp = try arena.allocator().print("/dev/input/{s}", .{entry.name});
                    //     try volumes.add(.{ .src = tmp, .dst = tmp, .opt = .rw }, &args);
                    // }
                },
            }
        } else {
            try args.append(item);
        }
    }

    for (args.items.items) |item| {
        std.log.debug("{s}", .{item});
    }

    std.process.replace(io, .{ .argv = args.items.items }) catch return 1;
}
