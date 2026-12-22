const std = @import("std");
const support = @import("support");

pub const Ctx = struct {
    gpa: std.mem.Allocator,

    name_storage: std.ArrayList(u8) = .empty,
    fns: std.ArrayList(Fn) = .empty,
    types: std.ArrayList(Type) = .empty,
    protos: std.ArrayList(Proto) = .empty,

    struct_trie: std.array_hash_map.Auto(StructTrieEdge, ?Type.Struct) = .empty,
    arrays: std.ArrayList(Type.Array) = .empty,

    const StructTrieEdge = packed struct(u64) {
        pub const Parent = enum(u32) {
            none = std.math.maxInt(u32),
            _,
        };

        added_ty: Type,
        parent: Parent = .none,
    };

    pub fn init(gpa: std.mem.Allocator) Ctx {
        return .{
            .gpa = gpa,
            .arena = .init(gpa),
        };
    }

    pub fn deinit(self: *Ctx) void {
        defer self.* = undefined;

        self.name_storage.deinit(self.gpa);
        self.types.deinit(self.gpa);
        self.protos.deinit(self.gpa);
        self.struct_trie.deinit(self.gpa);
        self.arrays.deinit(self.gpa);

        for (self.fns.items) |f| {
            f.deinit(self.gpa);
        }
        self.fns.deinit(self.gpa);
    }

    pub fn printer(self: Ctx, w: *std.Io.Writer, options: Printer.Options) Printer {
        return .{ .ctx = &self, .w = w, .options = options };
    }

    pub fn storeName(self: Ctx, name: []const u8) !void {
        try self.name_storage.ensureUnusedCapacity(self.gpa, name.len + 1);
        self.name_storage.appendSliceAssumeCapacity(name);
        self.name_storage.appendAssumeCapacity(0);
    }
};

pub const Proto = struct {
    name_start: u32,
    typeinfo: support.IndexSlice, // [rettype, params...]

    pub fn name(proto: Proto, name_storage: []const u8) []const u8 {
        return std.mem.span(@as([*:0]const u8, @ptrCast(name_storage[proto.name_start..])));
    }

    pub fn rettype(proto: Proto, types: []const Type) Type {
        return proto.typeinfo.extract(types)[0];
    }

    pub fn params(proto: Proto, types: []const Type) []const Type {
        return proto.typeinfo.extract(types)[1..];
    }
};

pub const Fn = struct {
    proto: Proto,
    body: std.MultiArrayList(Block), // keep entry first
    extras: support.IndexSlice.Pool(u32),

    pub fn deinit(self: *Fn, gpa: std.mem.Allocator) void {
        defer self.* = undefined;

        for (0..self.body.len) |i| {
            self.body.items(.insts)[i].deinit(gpa);
        }
        self.body.deinit(gpa);
        self.extras.deinit(gpa);
    }
};

pub const Terminator = union(enum) {
    ret: Ref,
    jump: u32, // index of `Call`
    br: struct {
        cond: Ref,
        onTrue: u32, // index of `Call`
        onFalse: u32, // index of `Call`
    },
};

pub const Block = struct {
    params: support.IndexSlice = .empty, // slice of `Type`s
    insts: std.ArrayList(Inst) = .empty,
    term: Terminator,
};

pub const Call = struct {
    dest: u32, // `Proto` or `Block` index in the current function
    args: support.IndexSlice, // slice of `Ref`s
};

pub const Ref = packed struct(u32) {
    pub const Tag = enum(u3) {
        unit,
        tmp, // a temporary, data: tmp number
        proto, // function proto, data: index of `Proto`
        int, // small integer constants, data: integer value
        // constant, // large constant, data: index of `Const`
        slot, // stack slot, `data`: slot number
        block_arg, // block argument, `data`: arg number
        call, // call info, `data`: index of `Call`
    };

    tag: Tag,
    data: u29,

    pub const unit: Ref = .{ .tag = .unit, .data = undefined };
};

pub const Inst = struct {
    pub const Opcode = @import("opcodes.zig").Opcode;

    opcode: Opcode,
    ty: Type, // meaning depends on the context
    dest: Ref,
    args: [2]Ref = undefined,
};

pub const Type = packed struct(u32) {
    pub const Struct = support.IndexSlice; // slice of `Type`s
    pub const Array = struct { Type, u32 };

    pub const Tag = enum(u8) {
        unit = Primitive.unit,
        bit = Primitive.bit,
        i8 = Primitive.i8,
        i16 = Primitive.i16,
        i32 = Primitive.i32,
        i64 = Primitive.i64,
        ptr = Primitive.ptr,
        @"struct",
        array,
    };

    is_aggr: bool,
    data: packed union {
        aggr: packed struct(u31) {
            is_struct: bool,
            index: u30,
        },
        primitive: Primitive,
    },

    const Primitive = enum(u31) { unit, bit, i8, i16, i32, i64, ptr };

    pub fn tag(self: Type) Tag {
        if (self.is_aggr) {
            return if (self.data.aggr.is_struct) Tag.@"struct" else Tag.array;
        } else return @fromBackingInt(@backingInt(self.data.primitive));
    }

    pub const unit: Type = .{ .is_aggr = false, .data = .{ .primitive = .unit } };
    pub const bit: Type = .{ .is_aggr = false, .data = .{ .primitive = .bit } };
    pub const @"i8": Type = .{ .is_aggr = false, .data = .{ .primitive = .i8 } };
    pub const @"i16": Type = .{ .is_aggr = false, .data = .{ .primitive = .i16 } };
    pub const @"i32": Type = .{ .is_aggr = false, .data = .{ .primitive = .i32 } };
    pub const @"i64": Type = .{ .is_aggr = false, .data = .{ .primitive = .i64 } };
    pub const ptr: Type = .{ .is_aggr = false, .data = .{ .primitive = .ptr } };

    pub inline fn @"struct"(index: u32) Type {
        return .{ .is_aggr = true, .data = .{ .aggr = .{ .is_struct = true, .index = @intCast(index) } } };
    }

    pub inline fn array(index: u32) Type {
        return .{ .is_aggr = true, .data = .{ .aggr = .{ .is_struct = false, .index = @intCast(index) } } };
    }
};

pub const Printer = struct {
    pub const Options = struct {
        padding: u8 = 2,
    };

    w: *std.Io.Writer,
    ctx: *const Ctx,
    options: Options,

    pub fn printType(self: *Printer, t: Type) !void {
        switch (t.tag) {
            .unit => try self.w.writeAll("unit"),
            .bit => try self.w.writeAll("bit"),
            .i8 => try self.w.writeAll("int8"),
            .i16 => try self.w.writeAll("int16"),
            .i32 => try self.w.writeAll("int32"),
            .i64 => try self.w.writeAll("int64"),
            .ptr => try self.w.writeAll("ptr"),
            .@"struct" => {
                const fields = self.ctx.aggrs.items[t.aggr].@"struct";
                try self.w.writeAll("struct {");

                for (fields, 0..) |field, i| {
                    if (i == 0) {
                        try self.w.writeByte(' ');
                    } else {
                        try self.w.writeAll(", ");
                    }
                    try self.printType(field);

                    if (i == fields.len - 1) {
                        try self.w.writeByte(' ');
                    }
                }

                try self.w.writeByte('}');
            },
            .array => {
                const item_type, const len = self.ctx.aggrs.items[t.aggr].array;
                try self.w.print("[{d}]", .{len});
                try self.printType(item_type);
            },
        }
    }

    pub fn printFn(self: *Printer, f: Fn) !void {
        try self.w.print("fn {s}(", .{f.name});

        for (f.params, 0..) |param, i| {
            if (i > 0) {
                try self.w.writeAll(", ");
            }
            try self.printType(param);
        }

        try self.w.writeAll(") ");
        try self.printType(f.rettype);
        try self.w.writeByte('\n');

        for (0..f.body.len) |i| {
            try self.w.print("b{d}:\n", .{i});
            try self.printBlock(f.body.get(i));
        }
    }

    pub fn printBlock(self: *Printer, b: Block) !void {
        for (b.insts.items) |i| {
            try self.pad();
            try self.printInst(i);
        }

        try self.pad();
        switch (b.term) {
            .ret => |v| {
                try self.w.writeAll("ret ");
                try self.printRef(v);
            },
            .jump => |c| {
                try self.w.writeAll("jump ");
                try self.printBlockCall(c);
            },
            .br => |br| {
                try self.w.writeAll("br ");
                try self.printRef(br.cond);
                try self.w.writeAll(" then ");
                try self.printBlockCall(br.onTrue);
                try self.w.writeAll(" else ");
                try self.printBlockCall(br.onFalse);
            },
        }
    }

    fn printBlockCall(self: *Printer, c: Call) !void {
        try self.w.print("b{d}(", .{c.dest});
        for (c.args, 0..) |arg, i| {
            if (i > 0) {
                try self.w.writeAll(", ");
            }
            try self.printRef(arg);
        }
        try self.w.writeByte(')');
    }

    fn printFnCall(self: *Printer, c: Call) !void {
        const proto = self.ctx.protos.items[c.dest];

        try self.w.print("{s}(", .{proto.name(self.ctx.name_storage.items)});
        for (c.args, 0..) |arg, i| {
            if (i > 0) {
                try self.w.writeAll(", ");
            }
            try self.printRef(arg);
        }
        try self.w.writeByte(')');
    }

    pub fn printRef(self: *Printer, r: Ref) !void {
        switch (r.tag) {
            .unit => try self.w.writeAll("()"),
            .tmp => try self.w.print("v{d}", .{r.data}),
            .proto => {
                const proto = self.ctx.protos.items[r.data];
                try self.w.writeAll(proto.name(self.ctx.name_storage.items));
            },
            .int => try self.w.printInt(r.data, 10, .lower, .{}),
            .slot => try self.w.print("s{d}", .{r.data}),
            .block_arg => try self.w.print("a{d}", .{r.data}),
        }
    }

    pub fn printInst(self: *Printer, i: Inst) !void {
        if (i.dest.tag != .unit) {
            try self.printRef(i.dest);
            try self.w.writeAll(" = ");
        }

        const mnemonic = @tagName(i.opcode);
        try self.w.print("{s} ", .{mnemonic});
        try self.printType(i.ty);

        switch (i.opcode) {
            .add,
            .sub,
            .mul,
            .udiv,
            .sdiv,
            .urem,
            .srem,
            .shl,
            .lshr,
            .ashr,
            .@"and",
            .@"or",
            .xor,
            .cmp_eq,
            .cmp_ne,
            .cmp_slt,
            .cmp_sle,
            .cmp_sgt,
            .cmp_sge,
            .cmp_ult,
            .cmp_ule,
            .cmp_ugt,
            .cmp_uge,
            .gep,
            .load,
            .store,
            => {
                try self.w.writeByte(' ');
                try self.printRef(i.args[0]);
                try self.w.writeByte(' ');
                try self.printRef(i.args[1]);
            },

            .neg, .trunc, .sext, .zext, .bitcast, .call => {
                try self.w.writeByte(' ');
                try self.printRef(i.args[0]);
            },
        }

        try self.w.writeByte('\n');
    }

    fn pad(self: *Printer) !void {
        try self.w.splatByteAll(' ', self.options.padding);
    }
};
