const std = @import("std");

pub const Volume = struct {
    src: []const u8,
    dst: []const u8,
    opt: Option,

    pub fn format(self: *const Volume, w: *std.Io.Writer) !void {
        try w.print("{s}:{s}:{s}", .{ self.src, self.dst, @tagName(self.opt) });
    }

    // pub fn parse(src: []const u8) !Volume {
    //     var it  =std.mem.splitAny(u8, src, ":");
    //     const src = it.next() orelse return error.InvalidVolume;
    //     const dst = it.next() orelse return error.InvalidVolume;
    // }

    pub fn eql(a: Volume, b: Volume) bool {
        return a.opt == b.opt and std.mem.eql(u8, a.src, b.src) and std.mem.eql(u8, a.dst, b.dst);
    }

    pub const Option = enum { ro, rw, z, Z };
};
