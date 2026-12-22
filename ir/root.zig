const std = @import("std");
const support = @import("support");

pub const Ctx = struct {
    gpa: std.mem.Allocator,

    name_storage: std.ArrayList(u8) = .empty,
    fns: std.ArrayList(Fn) = .empty,
    types: std.ArrayList(Type) = .empty,
    protos: std.ArrayList(Proto) = .empty,
    calls: std.ArrayList(Call) = .empty,
    extras: support.IndexSlice.Pool(u32) = .empty,

    structs: std.array_hash_map.Auto(StructTrieEdge, ?Type.Struct) = .empty,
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
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Ctx) void {
        defer self.* = undefined;

        self.name_storage.deinit(self.gpa);
        self.types.deinit(self.gpa);
        self.protos.deinit(self.gpa);
        self.calls.deinit(self.gpa);
        self.extras.deinit(self.gpa);

        self.structs.deinit(self.gpa);
        self.arrays.deinit(self.gpa);

        for (self.fns.items) |*f| {
            f.deinit(self.gpa);
        }
        self.fns.deinit(self.gpa);
    }

    pub fn printer(self: Ctx, w: *std.Io.Writer, options: Printer.Options) Printer {
        return .{ .ctx = &self, .w = w, .options = options };
    }

    pub fn storeName(self: *Ctx, name: []const u8) !NameStart {
        const start: NameStart = @fromBackingInt(@intCast(self.name_storage.items.len));
        try self.name_storage.ensureUnusedCapacity(self.gpa, name.len + 1);
        self.name_storage.appendSliceAssumeCapacity(name);
        self.name_storage.appendAssumeCapacity(0);
        return start;
    }

    pub fn storeFn(self: *Ctx, f: Fn) !Fn.Index {
        const res: Fn.Index = @fromBackingInt(@intCast(self.fns.items.len));
        try self.fns.append(self.gpa, f);
        return res;
    }

    pub fn storeProto(self: *Ctx, p: Proto) !Proto.Index {
        const res: Proto.Index = @fromBackingInt(@intCast(self.protos.items.len));
        try self.protos.append(self.gpa, p);
        return res;
    }

    pub fn storeCall(self: *Ctx, c: Call) !Call.Index {
        const res: Call.Index = @fromBackingInt(@intCast(self.calls.items.len));
        try self.calls.append(self.gpa, c);
        return res;
    }

    pub fn storeTypes(self: *Ctx, n: u32) !support.IndexSlice {
        return .fromSlice(Type, self.types.items, try self.types.addManyAsSlice(self.gpa, n));
    }
};

pub const NameStart = enum(u32) { _ };

pub const Proto = struct {
    name_start: NameStart,
    typeinfo: support.IndexSlice, // [rettype, params...]

    pub const Index = enum(u32) { _ };

    pub fn name(proto: Proto, name_storage: []const u8) [*:0]const u8 {
        return @ptrCast(name_storage[@backingInt(proto.name_start)..]);
    }

    pub fn rettype(proto: Proto, types: []const Type) Type {
        return proto.typeinfo.extract(types)[0];
    }

    pub fn rettypeInCtx(proto: Proto, ctx: Ctx) Type {
        return proto.rettype(ctx.types.items);
    }

    pub fn params(proto: Proto, types: []const Type) []const Type {
        return proto.typeinfo.extract(types)[1..];
    }

    pub fn paramsInCtx(proto: Proto, ctx: Ctx) []const Type {
        return proto.params(ctx.types.items);
    }
};

pub const Fn = struct {
    proto: Proto.Index,
    body: std.MultiArrayList(Block) = .empty, // keep entry first

    pub const Index = enum(u32) { _ };

    pub fn deinit(self: *Fn, gpa: std.mem.Allocator) void {
        defer self.* = undefined;

        for (0..self.body.len) |i| {
            self.body.items(.insts)[i].deinit(gpa);
        }
        self.body.deinit(gpa);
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

    pub const Kind = enum {
        function,
        block,
    };

    pub const Index = enum(u32) { _ };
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

    pub const Tag = enum(@typeInfo(Primitive).@"enum".tag_type) {
        unit = @backingInt(Primitive.unit),
        bit = @backingInt(Primitive.bit),
        i8 = @backingInt(Primitive.i8),
        i16 = @backingInt(Primitive.i16),
        i32 = @backingInt(Primitive.i32),
        i64 = @backingInt(Primitive.i64),
        ptr = @backingInt(Primitive.ptr),
        @"struct",
        array,
    };

    kind: enum(u2) { array, @"struct", primitive },
    data: packed union {
        aggr: u30,
        primitive: Primitive,
    },

    const Primitive = enum(u30) { unit, bit, i8, i16, i32, i64, ptr };

    pub fn tag(self: Type) Tag {
        return switch (self.kind) {
            .array => Tag.array,
            .@"struct" => Tag.@"struct",
            .primitive => @bitCast(self.data.primitive),
        };
    }

    pub inline fn aggr(self: Type) u30 {
        return self.data.aggr;
    }

    pub const unit: Type = .{ .kind = .primitive, .data = .{ .primitive = .unit } };
    pub const bit: Type = .{ .kind = .primitive, .data = .{ .primitive = .bit } };
    pub const @"i8": Type = .{ .kind = .primitive, .data = .{ .primitive = .i8 } };
    pub const @"i16": Type = .{ .kind = .primitive, .data = .{ .primitive = .i16 } };
    pub const @"i32": Type = .{ .kind = .primitive, .data = .{ .primitive = .i32 } };
    pub const @"i64": Type = .{ .kind = .primitive, .data = .{ .primitive = .i64 } };
    pub const ptr: Type = .{ .kind = .primitive, .data = .{ .primitive = .ptr } };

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
        switch (t.tag()) {
            .unit => try self.w.writeAll("unit"),
            .bit => try self.w.writeAll("bit"),
            .i8 => try self.w.writeAll("int8"),
            .i16 => try self.w.writeAll("int16"),
            .i32 => try self.w.writeAll("int32"),
            .i64 => try self.w.writeAll("int64"),
            .ptr => try self.w.writeAll("ptr"),
            .@"struct" => {
                const fields = self.ctx.structs.values()[t.aggr()].?.extract(self.ctx.types.items);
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
                const item_type, const len = self.ctx.arrays.items[t.aggr()];
                try self.w.print("[{d}]", .{len});
                try self.printType(item_type);
            },
        }
    }

    pub fn printFn(self: *Printer, f: Fn) !void {
        const proto = self.ctx.protos.items[@backingInt(f.proto)];
        try self.w.print("fn {s}(", .{proto.name(self.ctx.name_storage.items)});

        for (proto.paramsInCtx(self.ctx.*), 0..) |param, i| {
            if (i > 0) {
                try self.w.writeAll(", ");
            }
            try self.printType(param);
        }

        try self.w.writeAll(") ");
        try self.printType(proto.rettypeInCtx(self.ctx.*));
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
                if (v.tag == .unit) {
                    try self.w.writeAll("ret");
                } else {
                    try self.w.writeAll("ret ");
                    try self.printRef(v);
                }
            },
            .jump => |c| {
                try self.w.writeAll("jump ");
                try self.printCall(self.ctx.calls.items[c], .block);
            },
            .br => |br| {
                try self.w.writeAll("br ");
                try self.printRef(br.cond);
                try self.w.writeAll(" then ");
                try self.printCall(self.ctx.calls.items[br.onTrue], .block);
                try self.w.writeAll(" else ");
                try self.printCall(self.ctx.calls.items[br.onFalse], .block);
            },
        }
    }

    fn printCall(self: *Printer, c: Call, kind: Call.Kind) !void {
        switch (kind) {
            .function => {
                const proto = self.ctx.protos.items[c.dest];
                try self.w.print("{s}(", .{proto.name(self.ctx.name_storage.items)});
            },
            .block => try self.w.print("b{d}(", .{c.dest}),
        }

        for (self.ctx.extras.extract(c.args), 0..) |arg, i| {
            if (i > 0) {
                try self.w.writeAll(", ");
            }
            try self.printRef(@fromBackingInt(arg));
        }
        try self.w.writeByte(')');
    }

    pub fn printRef(self: *Printer, r: Ref) std.Io.Writer.Error!void {
        switch (r.tag) {
            .unit => try self.w.writeAll("()"),
            .tmp => try self.w.print("v{d}", .{r.data}),
            .proto => {
                const proto = self.ctx.protos.items[r.data];
                try self.w.writeAll(std.mem.span(proto.name(self.ctx.name_storage.items)));
            },
            .int => try self.w.printInt(r.data, 10, .lower, .{}),
            .slot => try self.w.print("s{d}", .{r.data}),
            .block_arg => try self.w.print("a{d}", .{r.data}),
            .call => try self.printCall(self.ctx.calls.items[r.data], .function),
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

test {
    var ctx = Ctx.init(std.testing.allocator);
    defer ctx.deinit();

    const param_slice = try ctx.types.addManyAsSlice(ctx.gpa, 3);
    param_slice[0] = .unit;
    param_slice[1] = .i32;
    param_slice[2] = .ptr;

    const proto = try ctx.storeProto(.{
        .name_start = try ctx.storeName("main"),
        .typeinfo = .fromSlice(Type, ctx.types.items, param_slice),
    });

    var f = Fn{ .proto = proto };

    const entry: Block = .{ .term = .{ .ret = .unit } };

    try f.body.append(ctx.gpa, entry);

    _ = try ctx.storeFn(f);

    const locked_stderr = std.testing.io.lockStderr(&.{}, null) catch unreachable;
    defer std.testing.io.unlockStderr();

    var printer = ctx.printer(&locked_stderr.file_writer.interface, .{});
    try printer.printFn(f);
}
