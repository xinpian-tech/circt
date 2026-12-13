// RUN: circt-opt --ltl-canonicalize-clocks %s | FileCheck %s

// CHECK-LABEL: hw.module @HoistSameClock
hw.module @HoistSameClock(in %clk: i1, in %a: i1, in %b: i1) {
  // CHECK: %[[R:.+]] = ltl.clocked_repeat %a, posedge %clk, 0, 1 : i1
  // CHECK: %[[D:.+]] = ltl.clocked_delay %b, posedge %clk, 1, 0 : i1
  // CHECK: %[[C:.+]] = ltl.clocked_concat posedge %clk, %[[R]], %[[D]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[C]] : !ltl.sequence
  %r = ltl.clocked_repeat %a, posedge %clk, 0, 1 : i1
  %d = ltl.clocked_delay %b, posedge %clk, 1, 0 : i1
  %c = ltl.concat %r, %d : !ltl.sequence, !ltl.sequence
  verif.assert %c : !ltl.sequence
}

// CHECK-LABEL: hw.module @UnifyFromClockAliases
hw.module @UnifyFromClockAliases(in %clk: !seq.clock, in %a: i1, in %b: i1) {
  // CHECK: %[[C1:.+]] = seq.from_clock %clk
  // CHECK: %[[R:.+]] = ltl.clocked_repeat %a, posedge %[[C1]], 0, 1 : i1
  // CHECK: %[[D:.+]] = ltl.clocked_delay %b, posedge %[[C1]], 1, 0 : i1
  // CHECK: %[[CAT:.+]] = ltl.clocked_concat posedge %[[C1]], %[[R]], %[[D]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[CAT]] : !ltl.sequence
  %c1 = seq.from_clock %clk
  %c2 = seq.from_clock %clk
  %r = ltl.clocked_repeat %a, posedge %c1, 0, 1 : i1
  %d = ltl.clocked_delay %b, posedge %c2, 1, 0 : i1
  %cat = ltl.concat %r, %d : !ltl.sequence, !ltl.sequence
  verif.assert %cat : !ltl.sequence
}

// CHECK-LABEL: hw.module @UnifyWireAliases
hw.module @UnifyWireAliases(in %clk: i1, in %a: i1, in %b: i1) {
  // CHECK: %[[W:.+]] = hw.wire %clk
  // CHECK: %[[R:.+]] = ltl.clocked_atom %a, posedge %clk : i1
  // CHECK: %[[D:.+]] = ltl.clocked_delay %b, posedge %clk, 1, 0 : i1
  // CHECK: %[[CAT:.+]] = ltl.clocked_concat posedge %clk, %[[R]], %[[D]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[CAT]] : !ltl.sequence
  %w = hw.wire %clk : i1
  %r = ltl.clocked_atom %a, posedge %w : i1
  %d = ltl.clocked_delay %b, posedge %clk, 1, 0 : i1
  %cat = ltl.concat %r, %d : !ltl.sequence, !ltl.sequence
  verif.assert %cat : !ltl.sequence
}

// CHECK-LABEL: hw.module @PropagateThroughSequenceBooleanOps
hw.module @PropagateThroughSequenceBooleanOps(in %clk: i1, in %a: i1, in %b: i1, in %c: i1) {
  // CHECK: %[[OR:.+]] = ltl.or
  // CHECK: %[[D:.+]] = ltl.clocked_delay %c, posedge %clk, 1, 0 : i1
  // CHECK: %[[CAT:.+]] = ltl.clocked_concat posedge %clk, %[[OR]], %[[D]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[CAT]] : !ltl.sequence
  %s0 = ltl.clocked_repeat %a, posedge %clk, 0, 1 : i1
  %s1 = ltl.clocked_atom %b, posedge %clk : i1
  %or = ltl.or %s0, %s1 : !ltl.sequence, !ltl.sequence
  %d = ltl.clocked_delay %c, posedge %clk, 1, 0 : i1
  %cat = ltl.concat %or, %d : !ltl.sequence, !ltl.sequence
  verif.assert %cat : !ltl.sequence
}

// CHECK-LABEL: hw.module @PreserveMixedClocksAndEdges
hw.module @PreserveMixedClocksAndEdges(in %clk0: i1, in %clk1: i1, in %a: i1, in %b: i1) {
  // CHECK: %[[A0:.+]] = ltl.clocked_atom %a, posedge %clk0 : i1
  // CHECK: %[[D1:.+]] = ltl.clocked_delay %b, posedge %clk1, 1, 0 : i1
  // CHECK: %[[M0:.+]] = ltl.concat %[[A0]], %[[D1]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[M0]] : !ltl.sequence
  %a0 = ltl.clocked_atom %a, posedge %clk0 : i1
  %d1 = ltl.clocked_delay %b, posedge %clk1, 1, 0 : i1
  %m0 = ltl.concat %a0, %d1 : !ltl.sequence, !ltl.sequence
  verif.assert %m0 : !ltl.sequence

  // CHECK: %[[D2:.+]] = ltl.clocked_delay %b, negedge %clk0, 1, 0 : i1
  // CHECK: %[[M1:.+]] = ltl.concat %[[A0]], %[[D2]] : !ltl.sequence, !ltl.sequence
  // CHECK: verif.assert %[[M1]] : !ltl.sequence
  %d2 = ltl.clocked_delay %b, negedge %clk0, 1, 0 : i1
  %m1 = ltl.concat %a0, %d2 : !ltl.sequence, !ltl.sequence
  verif.assert %m1 : !ltl.sequence

  // CHECK: %[[M2:.+]] = ltl.concat %a, %[[D2]] : i1, !ltl.sequence
  // CHECK: verif.assert %[[M2]] : !ltl.sequence
  %m2 = ltl.concat %a, %d2 : i1, !ltl.sequence
  verif.assert %m2 : !ltl.sequence
}
