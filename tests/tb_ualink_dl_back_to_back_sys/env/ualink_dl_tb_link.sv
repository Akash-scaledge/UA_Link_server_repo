`ifndef UALINK_DL_TB_LINK_SV
`define UALINK_DL_TB_LINK_SV

// ----------------------------------------------------------------------------
// Stands in for the PL, one direction. Forwards every DL Flit without delay and
// can corrupt one of them. It forwards a clone, so that the transmitted object
// stays intact for the TX checker.
// ----------------------------------------------------------------------------
class ualink_dl_tb_link extends uvm_subscriber #(ualink_dl_flit);

  `uvm_component_utils(ualink_dl_tb_link)

  uvm_analysis_port #(ualink_dl_flit) out_ap;

  int unsigned corrupt_nth;       // 1 = first flit, 0 = none
  int unsigned corrupt_byte = 100;
  bit [7:0]    corrupt_mask = 8'h01;

  int unsigned n_flits;

  function new(string name = "ualink_dl_tb_link", uvm_component parent = null);
    super.new(name, parent);
    out_ap = new("out_ap", this);
  endfunction

  virtual function void write(ualink_dl_flit t);
    ualink_dl_flit copy;
    if (!$cast(copy, t.clone())) `uvm_fatal("DL_LINK", "clone failed")
    n_flits++;
    if (n_flits == corrupt_nth) begin
      copy.raw[corrupt_byte] = copy.raw[corrupt_byte] ^ corrupt_mask;
      `uvm_info("DL_LINK", $sformatf("DL Flit %0d corrupted at byte %0d", n_flits, corrupt_byte), UVM_LOW)
    end
    out_ap.write(copy);
  endfunction

endclass: ualink_dl_tb_link

`endif // UALINK_DL_TB_LINK_SV
