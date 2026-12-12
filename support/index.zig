const std = @import("std");
const builtin = @import("builtin");

// deduplicate indices in release mode
// this disables index type safety, but it should not be necessary after a debug build
pub const index = if (builtin.optimize != .debug) indexAccurate else indexSmall;
pub const indexAndIndexOpt = if (builtin.optimize != .debug) indexAndIndexOptAccurate else indexAndIndexOptSmall;

const IndexSingleUnmarked = indexAccurate(void);
fn indexSmall(comptime _: type) type {
    return IndexSingleUnmarked;
}

fn indexAccurate(comptime Of: type) type {
    return enum(u32) {
        _,

        const Marker = Of;

        pub fn fromInt(i: u32) @This() {
            return @fromBackingInt(i);
        }

        pub fn toInt(self: @This()) u32 {
            return @backingInt(self);
        }
    };
}

const IndexUnmarked = indexAndIndexOptAccurate(void).@"0";
const IndexOptUnmarked = indexAndIndexOptAccurate(void).@"1";
fn indexAndIndexOptSmall(comptime _: type) struct { type, type } {
    return .{ IndexUnmarked, IndexOptUnmarked };
}

fn indexAndIndexOptAccurate(comptime Of: type) struct { type, type } {
    const Tmp = struct {
        pub const Index = enum(u32) {
            _,

            const Marker = Of;

            pub fn fromInt(i: u32) @This() {
                return @fromBackingInt(i);
            }

            pub fn toInt(self: @This()) u32 {
                return @backingInt(self);
            }

            pub fn toOpt(self: @This()) IndexOpt {
                std.debug.assert(@backingInt(self) != @backingInt(IndexOpt.none));
                return @fromBackingInt(@backingInt(self));
            }
        };

        pub const IndexOpt = enum(u32) {
            none = std.math.maxInt(u32),
            _,

            pub fn toInt(self: @This()) ?u32 {
                if (self == .none) {
                    return null;
                }
                return @backingInt(self);
            }

            pub fn toIndex(self: @This()) ?Index {
                if (self == .none) {
                    return null;
                }
                return @fromBackingInt(@backingInt(self));
            }
        };
    };

    return .{ Tmp.Index, Tmp.IndexOpt };
}
