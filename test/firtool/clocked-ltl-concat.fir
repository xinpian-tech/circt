; RUN: firtool %s | FileCheck %s
FIRRTL version 4.0.0

circuit ConcatClockHoist:
  public module ConcatClockHoist:
    input clock: Clock
    input a: UInt<1>
    input b: UInt<1>

    node ca = intrinsic(circt_ltl_clocked_atom<edge="posedge"> : UInt<1>, a, clock)
    node cb = intrinsic(circt_ltl_clocked_atom<edge="posedge"> : UInt<1>, b, clock)

    ; Same-clock concat hoists the common clocking event so nullable LHS paths stay valid.
    node rn = intrinsic(circt_ltl_clocked_repeat<base=0, more=1, edge="posedge"> : UInt<1>, ca, clock)
    node db = intrinsic(circt_ltl_clocked_delay<delay=1, length=0, edge="posedge"> : UInt<1>, cb, clock)
    node cn = intrinsic(circt_ltl_concat : UInt<1>, rn, db)
    ; CHECK: assert property (@(posedge clock) a[*0:1] ##1 b);
    intrinsic(circt_verif_assert, cn)
