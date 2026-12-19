// RUN: circt-verilog %s | FileCheck %s
// REQUIRES: slang
// UNSUPPORTED: valgrind

module Leaf
    (input wire d,
     output wire q);
  assign q = ~d;
endmodule

// Bit-sliced wire driven by submodule output ports must combine and promote
// out of LLHD completely.
// CHECK-LABEL: hw.module @BitSlicedWireFromInstances
module BitSlicedWireFromInstances
    (input wire [3 : 0] d,
     output wire [3 : 0] q);
  // CHECK-NOT: llhd.
  // CHECK: [[R:%.+]] = comb.concat [[D:%.+]], [[C:%.+]], [[B:%.+]], [[A:%.+]] :
  // CHECK: [[A]] = hw.instance "u0" @Leaf
  // CHECK: [[B]] = hw.instance "u1" @Leaf
  // CHECK: [[C]] = hw.instance "u2" @Leaf
  // CHECK: [[D]] = hw.instance "u3" @Leaf
  // CHECK: hw.output [[R]] : i4
  wire [3 : 0] acc;
  Leaf u0(.d(d[0]),
          .q(acc[0]));
  Leaf u1(.d(d[1]),
          .q(acc[1]));
  Leaf u2(.d(d[2]),
          .q(acc[2]));
  Leaf u3(.d(d[3]),
          .q(acc[3]));
  assign q = acc;
endmodule

// Ripple-carry bit-sliced wire (each bit reading the previous bit of the same
// wire) must lower to pure combinational logic with no remaining LLHD ops.
// CHECK-LABEL: hw.module @RippleCarryWire
module RippleCarryWire
    (input wire ci,
     input wire [3 : 0] di,
     input wire [3 : 0] s,
     output wire [3 : 0] co);
  // CHECK-NOT: llhd.
  // CHECK: [[R:%.+]] = comb.concat [[D:%.+]], [[C:%.+]], [[B:%.+]], [[A:%.+]] :
  // CHECK-DAG: [[A]] = comb.mux {{.*}}, %ci, {{.*}} : i1
  // CHECK-DAG: [[B]] = comb.mux {{.*}}, [[A]], {{.*}} : i1
  // CHECK-DAG: [[C]] = comb.mux {{.*}}, [[B]], {{.*}} : i1
  // CHECK-DAG: [[D]] = comb.mux {{.*}}, [[C]], {{.*}} : i1
  // CHECK: hw.output [[R]] : i4
  assign co[0] = s[0] ? ci : di[0];
  assign co[1] = s[1] ? co[0] : di[1];
  assign co[2] = s[2] ? co[1] : di[2];
  assign co[3] = s[3] ? co[2] : di[3];
endmodule
