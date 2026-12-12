const std = @import("std");

const index_impl = @import("index.zig");
pub const index = index_impl.index;
pub const indexAndIndexOpt = index_impl.indexAndIndexOpt;

pub const doubly_linked_list = @import("doubly_linked_list.zig");
pub const DoublyLinkedList = doubly_linked_list.List;

test {
    _ = index_impl;
    _ = doubly_linked_list;
}
