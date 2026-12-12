const std = @import("std");

pub fn ArrayListContext(comptime T: type, comptime Index: type) type {
    return struct {
        list: []T,

        pub fn getFieldPtr(
            self: @This(),
            comptime field: std.meta.FieldEnum(T),
            index: Index,
        ) *@FieldType(T, @tagName(field)) {
            return &@field(self.list[index.toInt()], @tagName(field));
        }
    };
}

pub fn MultiArrayListContext(comptime T: type, comptime Index: type) type {
    return struct {
        list: std.MultiArrayList(T).Slice,

        pub fn getFieldPtr(
            self: @This(),
            comptime field: std.meta.FieldEnum(T),
            index: Index,
        ) *@FieldType(T, @tagName(field)) {
            return &self.list.items(field)[index.toInt()];
        }
    };
}

/// Doubly linked list built on an array.
/// See `Value.List` for an example.
pub fn List(
    /// A namespace that provides the following function:
    /// * `pub fn toOpt(self) IndexOpt`
    comptime Index: type,
    /// A namespace that provides constant `.none` and the following function:
    /// * `pub fn toIndex(self) ?Index`
    comptime IndexOpt: type,
    /// A namespace that provides the following function:
    /// * `pub fn getFieldPtr(self, comptime field: std.meta.FieldEnum(T), Index) *FieldType(field)`
    comptime Context: type,
) type {
    return struct {
        const Self = @This();

        first: IndexOpt,
        last: IndexOpt,
        len: u32,

        pub const empty: Self = .{ .first = .none, .last = .none, .len = 0 };

        pub const Iterator = struct {
            context: Context,
            cur: IndexOpt,

            pub fn next(self: *Iterator) ?Index {
                const res = self.cur.toIndex() orelse return null;
                self.cur = self.context.getFieldPtr(.next, res).*;
                return res;
            }
        };

        pub fn iterator(self: Self, context: Context) Iterator {
            return .{ .context = context, .cur = self.first };
        }

        pub fn contains(self: Self, context: Context, value: Index) bool {
            var iter = self.iterator(context);
            while (iter.next()) |v| {
                if (v == value) {
                    return true;
                }
            }
            return false;
        }

        pub fn prepend(self: *Self, context: Context, node_index: Index) void {
            self.len += 1;

            context.getFieldPtr(.next, node_index).* = self.first;
            if (self.first.toIndex()) |first| {
                context.getFieldPtr(.prev, first).* = node_index.toOpt();
            }

            self.first = node_index.toOpt();
            if (self.last == .none) {
                self.last = self.first;
            }
        }

        pub fn append(self: *Self, context: Context, node_index: Index) void {
            self.len += 1;

            context.getFieldPtr(.prev, node_index).* = self.last;
            if (self.last.toIndex()) |last| {
                context.getFieldPtr(.next, last).* = node_index.toOpt();
            }

            self.last = node_index.toOpt();
            if (self.first == .none) {
                self.first = self.last;
            }
        }

        pub fn insertBefore(self: *Self, context: Context, existing_node: Index, new_node: Index) void {
            if (existing_node == self.first.toIndex().?) {
                self.prepend(context, new_node);
            } else {
                self.len += 1;

                const existing_prev = context.getFieldPtr(.prev, existing_node);
                context.getFieldPtr(.next, existing_prev.toIndex().?).* = new_node;

                context.getFieldPtr(.prev, new_node).* = existing_prev.*;
                context.getFieldPtr(.next, new_node).* = existing_node;

                existing_prev.* = new_node.toOpt();
            }
        }

        pub fn insertAfter(self: *Self, context: Context, existing_node: Index, new_node: Index) void {
            if (existing_node == self.last.toIndex().?) {
                self.append(context, new_node);
            } else {
                self.len += 1;

                const existing_next = context.getFieldPtr(.next, existing_node);
                context.getFieldPtr(.prev, existing_next.toIndex().?).* = new_node.toOpt();

                context.getFieldPtr(.next, new_node).* = existing_next.*;
                context.getFieldPtr(.prev, new_node).* = existing_node.toOpt();

                existing_next.* = new_node.toOpt();
            }
        }

        pub fn popFirst(self: *Self, context: Context) Index {
            const next = context.getFieldPtr(.next, self.first.toIndex().?).*;
            self.context.getFieldPtr(.prev, next).* = .none;
            self.context.getFieldPtr(.next, self.first).* = .none;
            self.len -= 1;
            defer self.first = next;
            return self.first;
        }

        pub fn popLast(self: *Self, context: Context) Index {
            const prev = context.getFieldPtr(.prev, self.last.toIndex().?).*;
            self.context.getFieldPtr(.next, prev).* = .none;
            self.context.getFieldPtr(.prev, self.last).* = .none;
            self.len -= 1;
            defer self.last = prev;
            return self.last;
        }

        pub fn remove(self: *Self, context: Context, node: Index) void {
            if (node == self.first) {
                _ = self.popFirst(context);
            } else if (node == self.last) {
                _ = self.popLast(context);
            } else {
                self.len -= 1;

                const prev = context.getFieldPtr(.prev, node).*;
                const next = context.getFieldPtr(.next, node).*;
                context.getFieldPtr(.next, prev).* = next;
                context.getFieldPtr(.prev, next).* = prev;

                context.getFieldPtr(.prev, node).* = .none;
                context.getFieldPtr(.next, node).* = .none;
            }
        }
    };
}
