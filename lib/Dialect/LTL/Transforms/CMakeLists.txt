add_circt_dialect_library(CIRCTLTLTransforms
  CanonicalizeLTLClocks.cpp

  DEPENDS
  CIRCTLTLTransformsIncGen

  LINK_LIBS PUBLIC
  CIRCTHW
  CIRCTLTL
  CIRCTSeq
  CIRCTSV
  MLIRIR
  MLIRPass
)
