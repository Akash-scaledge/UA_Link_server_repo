`ifndef UALINK_TL_DL_TB_PKG_SV
`define UALINK_TL_DL_TB_PKG_SV

// TL and DL together. Compile after ualink_upli_top.sv and ualink_dl_pkg.sv.
package ualink_tl_dl_tb_pkg;

  `include "uvm_macros.svh"
  import uvm_pkg::*;

  import ualink_upli_enum_pkg::*;
  import ualink_upli_pkg::*;
  import ualink_tl_pkg::*;
  import ualink_dl_pkg::*;
  import ualink_upli_env_pkg::*;

  `uvm_analysis_imp_decl(_tl_dl)

  `include "ualink_dl_tb_link.sv"     // these two from tb_ualink_dl_back_to_back_sys/env
  `include "ualink_dl_tb_cw_link.sv"
  `include "ualink_tl_dl_link.sv"
  `include "ualink_tl_dl_env.sv"

endpackage: ualink_tl_dl_tb_pkg

`endif // UALINK_TL_DL_TB_PKG_SV
