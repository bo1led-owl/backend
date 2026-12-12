const std = @import("std");

pub fn List(comptime Index: type) type {
    return struct {
        const Self = @This();

        const marker = Index;
        begin: u32,

        pub const empty: Self = .{ .begin = 0 };

        pub fn len(self: Self, pool: Pool(Index)) u32 {
            if (self.begin == 0) {
                return 0;
            }

            return pool.data.items[self.begin - 1].toInt();
        }

        pub fn capacity(self: Self, pool: Pool(Index)) u32 {
            return std.math.ceilPowerOfTwoAssert(u32, self.len(pool));
        }

        pub fn slice(self: Self, pool: Pool(Index)) []Index {
            return pool.data.items[self.begin..][0..self.len(pool)];
        }

        pub fn append(self: *Self, gpa: std.mem.Allocator, pool: *Pool(Index), item: Index) void {
            const l = self.len(pool.*);
            const c = self.capacity(pool.*);

            std.debug.assert(l <= c);
            if (l == c) {
                self.begin = pool.realloc(gpa, self.begin, std.math.ceilPowerOfTwoAssert(u32, c + 1));
            }

            pool.data[self.begin + l] = item;
            pool.data.items[self.begin - 1] = .fromInt(l + 1);
        }
    };
}

pub fn Pool(comptime Index: type) type {
    const min_size_class = 2;
    const max_size_class = std.math.maxInt(u32);
    const size_classes = @log2(max_size_class) - @log2(min_size_class);

    return struct {
        const Self = @This();

        data: std.ArrayList(Index),
        free_lists: [size_classes]?u32,

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            defer self.* = undefined;
            self.data.deinit(gpa);
        }

        // TODO
        pub fn alloc(self: *Self, gpa: std.mem.Allocator) u32 {}
        pub fn realloc(self: *Self, gpa: std.mem.Allocator, begin: u32, new_class: u32) u32 {}
        pub fn free() void {}
    };
}
