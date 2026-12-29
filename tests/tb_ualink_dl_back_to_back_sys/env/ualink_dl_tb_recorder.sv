`ifndef UALINK_DL_TB_RECORDER_SV
`define UALINK_DL_TB_RECORDER_SV

// Keeps every transmitted DL Flit, so that a test can check exact values.
class ualink_dl_tb_recorder extends uvm_subscriber #(ualink_dl_flit);

  `uvm_component_utils(ualink_dl_tb_recorder)

  ualink_dl_flit flits[$];

  function new(string name = "ualink_dl_tb_recorder", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void write(ualink_dl_flit t);
    flits.push_back(t);
  endfunction

  // n counts from 1. The bytes are given in the order in which they are sent:
  //   sh  = SH0 .. SH4,  fh = FH0 .. FH2,  crc = CRC0 .. CRC3
  // The CRC covers all other bytes, so a match means the whole flit is right.
  virtual function void expect_flit(int unsigned n, bit [39:0] sh, bit [23:0] fh, bit [31:0] crc);
    ualink_dl_flit f;
    bit [39:0]     act_sh;
    bit [23:0]     act_fh;
    bit [31:0]     act_crc;
    if (n == 0 || n > flits.size()) begin
      `uvm_error("DL_GOLDEN", $sformatf("DL Flit %0d expected, only %0d were sent", n, flits.size()))
      return;
    end
    f       = flits[n - 1];
    act_sh  = {f.raw[67], f.raw[195], f.raw[323], f.raw[451], f.raw[579]};
    act_fh  = {f.raw[624], f.raw[625], f.raw[626]};
    act_crc = {f.raw[636], f.raw[637], f.raw[638], f.raw[639]};
    if (act_sh != sh || act_fh != fh || act_crc != crc)
      `uvm_error("DL_GOLDEN", $sformatf("DL Flit %0d: SH %010h FH %06h CRC %08h, expected SH %010h FH %06h CRC %08h\n%s",
                                        n, act_sh, act_fh, act_crc, sh, fh, crc, f.hex_dump()))
    else
      `uvm_info("DL_GOLDEN", $sformatf("DL Flit %0d matches: SH %010h FH %06h CRC %08h", n, sh, fh, crc), UVM_LOW)
  endfunction

endclass: ualink_dl_tb_recorder

`endif // UALINK_DL_TB_RECORDER_SV
