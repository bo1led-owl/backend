const Value = @This();

const std = @import("std");
const support = @import("support");
const Context = @import("Context.zig");
const BasicBlock = @import("BasicBlock.zig");
const Type = @import("Type.zig");
const Function = @import("Function.zig");

pub const Index = support.indexAndIndexOpt(Value).@"0";
pub const IndexOpt = support.indexAndIndexOpt(Value).@"1";

pub const List = support.DoublyLinkedList(
    Index,
    IndexOpt,
    support.doubly_linked_list.MultiArrayListContext(Value, Index),
);

kind: Kind,
ty: Type.Handle,
data: Data = undefined,

// Because most of the values are instructions, it is beneficial to store `prev` and `next` here.
// Fields are used in different lists depending on value kind, for example:
// * for instructions it is the list of instructions of a basic block
// * for stack slots it is the list of stack slots of a function
// * for block arguments it is the list of arguments of a basic block
prev: Value.IndexOpt = .none,
next: Value.IndexOpt = .none,

pub const Kind = enum(u8) {
    /// reference to a block argument
    block_argument,
    /// a dedicated stack slot
    /// TODO: untyped?
    stack_slot,
    /// integer constant
    /// `data` is `constant`
    constant,
    /// a function reference
    /// `data` is `function`
    function_ref,
    /// truncation instruction
    /// `data` is `unary`
    truncate,
    /// sign extend instruction
    /// `data` is `unary`
    sign_extend,
    /// zero extend instruction
    /// `data` is `unary`
    zero_extend,
    /// negation instruction
    /// `data` is `unary`
    negate,
    /// addition instruction
    /// `data` is `binary`
    add,
    /// subtraction instruction
    /// `data` is `binary`
    sub,
    /// multiplication instruction
    /// `data` is `binary`
    mul,
    /// signed division instruction
    /// `data` is `binary`
    sdiv,
    /// unsigned division instruction
    /// `data` is `binary`
    udiv,
    /// equality comparison instruction
    /// `data` is `binary`
    cmp_eq,
    /// inequality comparison instruction
    /// `data` is `binary`
    cmp_ne,
    /// signed less-than comparison instruction
    /// `data` is `binary`
    cmp_slt,
    /// signed greater-than comparison instruction
    /// `data` is `binary`
    cmp_sgt,
    /// signed less-than-or-equal comparison instruction
    /// `data` is `binary`
    cmp_sle,
    /// signed greater-than-or-equal comparison instruction
    /// `data` is `binary`
    cmp_sge,
    /// unsigned less-than comparison instruction
    /// `data` is `binary`
    cmp_ult,
    /// unsigned greater-than comparison instruction
    /// `data` is `binary`
    cmp_ugt,
    /// unsigned less-than-or-equal comparison instruction
    /// `data` is `binary`
    cmp_ule,
    /// unsigned greater-than-or-equal comparison instruction
    /// `data` is `binary`
    cmp_uge,
    /// load from a stack slot instruction
    /// `data` is `unary`
    stack_load,
    /// store into a stack slot instruction
    /// `data` is `store`
    stack_store,
    /// take address of a stack slot instruction
    /// `data` is `unary`
    stack_address,
    /// load instruction
    /// `data` is `unary`
    load,
    /// store instruction
    /// `data` is `store`
    store,
    /// call instruction
    /// `data` is `call`
    call,
    /// jump instruction
    /// `data` is `jump`
    jump,
    /// branch instruction
    /// `data` is `br`
    br,
    /// return instruction
    /// `data` is `unary_opt`
    ret,

    pub fn isInstruction(self: Kind) bool {
        return switch (self) {
            .truncate,
            .sign_extend,
            .zero_extend,
            .negate,
            .add,
            .sub,
            .mul,
            .sdiv,
            .udiv,
            .cmp_eq,
            .cmp_ne,
            .cmp_slt,
            .cmp_sgt,
            .cmp_sle,
            .cmp_sge,
            .cmp_ult,
            .cmp_ugt,
            .cmp_ule,
            .cmp_uge,
            .stack_load,
            .stack_store,
            .stack_address,
            .load,
            .store,
            .jump,
            .br,
            .ret,
            .call,
            => true,
            .function_ref, .block_argument, .stack_slot, .constant => false,
        };
    }
};

pub const Data = union {
    constant: u64,
    function: Function.Index,
    unary: Value.Index,
    unary_opt: Value.IndexOpt,
    binary: struct { lhs: Value.Index, rhs: Value.Index },
    store: struct { dest: Value.Index, src: Value.Index },
    jump: struct {
        // extras format: [args...]
        dest: BasicBlock.Index,
        first_arg: Context.ExtraIndex,
    },
    br: struct {
        // extras format: [dest_true, args_true..., dest_false, args_false...]
        cond: Value.Index,
        extras_begin: Context.ExtraIndex,
    },
    call: struct {
        // extras format: [args...]
        callee: Value.Index,
        first_arg: Context.ExtraIndex,
    },
};

pub const info = struct {
    pub const Jump = struct {
        dest: BasicBlock.Index,
        args: []const Value.Index,
    };

    pub const Br = struct {
        cond: Value.Index,
        on_true: Jump,
        on_false: Jump,
    };

    pub const Call = struct {
        callee: Value.Index,
        args: []const Value.Index,
    };

    pub fn jump(ctx: Context, value: Value.Index) Jump {
        std.debug.assert(ctx.values.items(.kind)[value.toInt()] == .jump);

        const data = ctx.values.items(.data)[value.toInt()].jump;
        const dest = data.dest;
        const args: []const Value.Index = @ptrCast(ctx.getExtras(.{
            .begin = data.first_arg,
            .len = ctx.blocks.items[dest.toInt()].arguments.len,
        }));

        return .{ .dest = dest, .args = args };
    }

    pub fn br(ctx: Context, value: Value.Index) Br {
        std.debug.assert(ctx.values.items(.kind)[value.toInt()] == .br);

        const data = ctx.values.items(.data)[value.toInt()].br;

        const on_true_dest: BasicBlock.Index = .fromInt(ctx.extras.items[data.extras_begin.toInt()]);
        const on_true_n_args = ctx.blocks.items[on_true_dest.toInt()].arguments.len;
        const on_true_args: []const Value.Index = @ptrCast(ctx.getExtras(.{
            .begin = .fromInt(data.extras_begin.toInt() + 1),
            .len = on_true_n_args,
        }));
        const on_false_dest: BasicBlock.Index =
            .fromInt(ctx.extras.items[data.extras_begin.toInt() + on_true_n_args + 1]);
        const on_false_args: []const Value.Index = @ptrCast(ctx.getExtras(.{
            .begin = .fromInt(data.extras_begin.toInt() + on_true_n_args + 2),
            .len = ctx.blocks.items[on_false_dest.toInt()].arguments.len,
        }));

        return .{
            .cond = data.cond,
            .on_true = .{
                .dest = on_true_dest,
                .args = on_true_args,
            },
            .on_false = .{
                .dest = on_false_dest,
                .args = on_false_args,
            },
        };
    }

    pub fn call(ctx: Context, value: Value.Index) Call {
        std.debug.assert(ctx.values.items(.kind)[value.toInt()] == .call);

        const data = ctx.values.items(.data)[value.toInt()].call;
        const callee_index = data.callee;

        const callee_type_handle = ctx.values.items(.ty)[callee_index.toInt()];
        std.debug.assert(callee_type_handle.kind == .function);
        const callee_type = ctx.getFullFunctionType(callee_type_handle.aggregate_index);

        const args: []const Value.Index = @ptrCast(ctx.getExtras(.{
            .begin = data.first_arg,
            .len = @intCast(callee_type.params.len),
        }));

        return .{ .callee = callee_index, .args = args };
    }
};
