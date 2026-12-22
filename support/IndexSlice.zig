const IndexSlice = @This();

const std = @import("std");

start: u32,
len: u32,

pub const empty: IndexSlice = .{ .start = 0, .len = 0 };

pub fn fromSlice(comptime T: type, storage: []const T, slice: []const T) IndexSlice {
    return .{ .start = @intCast(slice.ptr - storage.ptr), .len = @intCast(slice.len) };
}

pub fn extract(self: IndexSlice, storage: anytype) @TypeOf(storage) {
    return storage[self.start..][0..self.len];
}

pub fn capacityInPool(self: IndexSlice) u32 {
    return std.math.ceilPowerOfTwoAssert(usize, self.len);
}

pub fn Pool(comptime T: type) type {
    return struct {
        const PoolT = @This();

        storage: std.ArrayList(T),

        pub const empty: PoolT = .{ .storage = .empty };

        pub fn deinit(self: *PoolT, gpa: std.mem.Allocator) void {
            defer self.* = undefined;
            self.storage.deinit(gpa);
        }

        pub fn extract(self: PoolT, slice: IndexSlice) []T {
            return slice.extract(self.storage.items);
        }

        pub fn make(self: *PoolT, gpa: std.mem.Allocator, n: u32) !IndexSlice {
            if (n == 0) {
                return .empty;
            }

            const res = IndexSlice{ .start = @intCast(self.storage.items.len), .len = n };
            try self.storage.resize(gpa, res.start + res.capacity());
            return res;
        }

        pub fn append(self: *PoolT, gpa: std.mem.Allocator, items: IndexSlice, x: T) !IndexSlice {
            var items_mut = items;

            if (items.capacity() < items.len + 1) {
                if (items.start + items.capacity() < self.storage.items.len) {
                    items_mut = try make(T, gpa, self.storage, items.len + 1);
                } else {
                    try self.storage.resize(gpa, self.storage.items.len + 1);
                    items_mut.len += 1;
                }
            } else {
                items_mut.len += 1;
            }

            self.extract(items_mut)[items.len] = x;
            return items_mut;
        }
    };
}
