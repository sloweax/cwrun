const std = @import("std");

pub const Device = struct {
    src: []const u8,
    dst: []const u8,
    r: bool,
    w: bool,
    m: bool,

    pub fn format(self: *const Device, w: *std.Io.Writer) !void {
        try w.print("{s}:{s}:{s}{s}{s}", .{
            self.src,
            self.dst,
            if (self.r) "r" else "",
            if (self.w) "w" else "",
            if (self.m) "m" else "",
        });
    }

    pub fn eql(a: Device, b: Device) bool {
        return a.r == b.r and a.w == b.w and a.m == b.m and
            std.mem.eql(u8, a.src, b.src) and std.mem.eql(u8, a.dst, b.dst);
    }
};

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

pub const StringIteratorError = error{
    // MissingEscapeSequence,
    MissingQuote,
};

pub const StringIterator = struct {
    s: []const u8,
    a: std.mem.Allocator,
    arr: std.ArrayList(u8) = .empty,
    i: usize = 0,

    pub fn init(a: std.mem.Allocator, s: []const u8) StringIterator {
        return .{
            .a = a,
            .s = s,
        };
    }

    pub fn deinit(self: *StringIterator) void {
        self.arr.deinit(self.a);
    }

    pub fn set(self: *StringIterator, s: []const u8) void {
        self.i = 0;
        self.s = s;
    }

    pub fn next(self: *StringIterator) !?[]u8 {
        self.arr.clearRetainingCapacity();

        var quote: ?u8 = null;
        var empty = false;

        while (self.i < self.s.len) : (self.i += 1) {
            const c = self.s[self.i];
            switch (c) {
                ' ', '\t'...'\r' => {
                    if (quote != null) {
                        try self.arr.append(self.a, c);
                    } else if (empty or self.arr.items.len != 0) {
                        self.i += 1;
                        return self.arr.items;
                    }
                },
                // '\\' => {
                //     self.i += 1;
                //     if (self.i == self.s.len) return StringIteratorError.MissingEscapeSequence;
                //     try self.arr.append(self.a, switch (self.s[self.i]) {
                //         'n' => '\n',
                //         'r' => '\r',
                //         't' => '\t',
                //         '\\' => '\\',
                //         else => self.s[self.i],
                //     });
                // },
                '"', '\'' => {
                    if (quote) |q| {
                        if (c == q) {
                            quote = null;
                            empty = true;
                        } else {
                            try self.arr.append(self.a, c);
                        }
                    } else {
                        quote = c;
                    }
                },
                else => {
                    try self.arr.append(self.a, c);
                },
            }
        }

        if (quote != null) return StringIteratorError.MissingQuote;
        if (self.arr.items.len == 0 and !empty) return null;
        return self.arr.items;
    }
};

test StringIterator {
    const a = std.testing.allocator;
    var it = StringIterator.init(a, " ab  c d");
    defer it.deinit();
    try expectEqualOptStrings("ab", try it.next());
    try expectEqualOptStrings("c", try it.next());
    try expectEqualOptStrings("d", try it.next());
    try expectEqualOptStrings(null, try it.next());

    it.set("'a b c");
    try std.testing.expectError(StringIteratorError.MissingQuote, it.next());

    // it.set(" \\");
    // try std.testing.expectError(StringIteratorError.MissingEscapeSequence, it.next());

    it.set(
        \\'a " b  c'
    );
    try expectEqualOptStrings("a \" b  c", try it.next());
    try expectEqualOptStrings(null, try it.next());

    it.set(
        \\"a ' b  c"
    );
    try expectEqualOptStrings("a ' b  c", try it.next());
    try expectEqualOptStrings(null, try it.next());

    it.set(
        \\  "a ' b  c"
        \\  a b c
        \\  'a " b  c'
        \\  'a  b  c'
        \\  "a  b  c"
        \\  "a ' b  c"'a " b  c'
    );
    try expectEqualOptStrings("a ' b  c", try it.next());
    try expectEqualOptStrings("a", try it.next());
    try expectEqualOptStrings("b", try it.next());
    try expectEqualOptStrings("c", try it.next());
    try expectEqualOptStrings("a \" b  c", try it.next());
    try expectEqualOptStrings("a  b  c", try it.next());
    try expectEqualOptStrings("a  b  c", try it.next());
    try expectEqualOptStrings("a ' b  ca \" b  c", try it.next());
    try expectEqualOptStrings(null, try it.next());

    it.set("'' \"\"");
    try expectEqualOptStrings("", try it.next());
    try expectEqualOptStrings("", try it.next());
    try expectEqualOptStrings(null, try it.next());

    it.set("'abc'd'e''fg'");
    try expectEqualOptStrings("abcdefg", try it.next());
    try expectEqualOptStrings(null, try it.next());
}

fn expectEqualOptStrings(a: ?[]const u8, b: ?[]const u8) !void {
    if (a) |A| {
        if (b) |B| {
            return std.testing.expect(std.mem.eql(u8, A, B));
        }
        return std.testing.expect(false);
    }
    return std.testing.expect(b == null);
}
