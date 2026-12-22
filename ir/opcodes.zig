pub const Opcode = enum {
    add,
    sub,
    mul,
    udiv,
    sdiv,
    urem,
    srem,
    shl,
    lshr,
    ashr,
    @"and",
    @"or",
    xor,

    neg,

    trunc,
    sext,
    zext,

    bitcast,

    cmp_eq,
    cmp_ne,
    cmp_slt,
    cmp_sle,
    cmp_sgt,
    cmp_sge,
    cmp_ult,
    cmp_ule,
    cmp_ugt,
    cmp_uge,

    gep,

    load,
    store,

    call,
};
