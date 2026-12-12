const Function = @This();

const std = @import("std");
const support = @import("support");
const Type = @import("Type.zig");
const Value = @import("Value.zig");
const Context = @import("Context.zig");
const BasicBlock = @import("BasicBlock.zig");

pub const Index = support.index(Function);

ty: Type.Handle,
stack_slots: Value.List = .empty,

/// entry block is the first one
/// if this list is empty, then function is considered extern
blocks: support.DoublyLinkedList(
    BasicBlock.Index,
    BasicBlock.IndexOpt,
    support.doubly_linked_list.ArrayListContext(BasicBlock, BasicBlock.Index),
),
