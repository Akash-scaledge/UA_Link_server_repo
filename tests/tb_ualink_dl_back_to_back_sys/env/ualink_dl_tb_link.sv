`ifndef UALINK_DL_TB_LINK_SV
`define UALINK_DL_TB_LINK_SV

// ----------------------------------------------------------------------------
// Stands in for the PL, one direction. Forwards every DL Flit without delay and
// can disturb the traffic on request:
//   corrupt_nth         change one byte of a flit (corrupt_byte, corrupt_mask)
//   corrupt_fix_crc     ... and make the CRC fit again, to reach the later checks
//   drop_nth            lose a flit
//   repeat_nth          deliver a flit twice
//   nop_max, send_nop() insert NOP Flits, which Release 1 does not send itself
// It forwards a clone, so that the transmitted object stays intact for the TX
// checker. Flits count from 1 over the whole test, 0 = none.
// ----------------------------------------------------------------------------
class ualink_dl_tb_link extends uvm_subscriber #(ualink_dl_flit);

  `uvm_component_utils(ualink_dl_tb_link)

  uvm_analysis_port #(ualink_dl_flit) out_ap;

  int unsigned corrupt_nth;
  int unsigned corrupt_byte = 100;
  bit [7:0]    corrupt_mask = 8'h01;
  bit          corrupt_fix_crc;
  int unsigned drop_nth;
  int unsigned repeat_nth;
  int unsigned nop_max;           // 0 to nop_max NOP Flits before every flit

  int unsigned n_flits;           // payload flits received from the transmitter
  int unsigned n_nops;            // NOP Flits inserted

  protected bit [8:0] m_last_seq; // Tx_last_seq of the spec, for the NOP Flits

  function new(string name = "ualink_dl_tb_link", uvm_component parent = null);
    super.new(name, parent);
    out_ap = new("out_ap", this);
  endfunction

  // After ualink_dl_env.reinit(): the sequence numbers start again.
  virtual function void restart();
    m_last_seq = 0;
  endfunction

  virtual function void write(ualink_dl_flit t);
    ualink_dl_flit       copy;
    ualink_dl_flit_hdr_t hdr = t.get_hdr();
    if (nop_max > 0) repeat ($urandom_range(nop_max, 0)) send_nop();

    if (!$cast(copy, t.clone())) `uvm_fatal("DL_LINK", "clone failed")
    n_flits++;
    m_last_seq = hdr.seq_no;
    if (n_flits == corrupt_nth) begin
      copy.raw[corrupt_byte] = copy.raw[corrupt_byte] ^ corrupt_mask;
      if (corrupt_fix_crc) copy.set_crc(copy.calc_crc());
      `uvm_info("DL_LINK", $sformatf("DL Flit %0d corrupted at byte %0d, mask %02h%s", n_flits, corrupt_byte,
                                     corrupt_mask, corrupt_fix_crc ? ", CRC valid" : ""), UVM_LOW)
    end
    if (n_flits == drop_nth) begin
      `uvm_info("DL_LINK", $sformatf("DL Flit %0d lost", n_flits), UVM_LOW)
      return;
    end
    out_ap.write(copy);
    if (n_flits == repeat_nth) begin
      `uvm_info("DL_LINK", $sformatf("DL Flit %0d delivered twice", n_flits), UVM_LOW)
      out_ap.write(copy);
    end
  endfunction

  // NOP Flit: op 0, payload 0, sequence number of the last payload flit
  // (spec Table 6-14 and 6.6.6.1).
  virtual function void send_nop();
    ualink_dl_flit       nop = ualink_dl_flit::type_id::create("nop");
    ualink_dl_flit_hdr_t hdr = '0;
    hdr.seq_no = m_last_seq;
    nop.set_hdr(hdr);
    nop.set_crc(nop.calc_crc());
    n_nops++;
    out_ap.write(nop);
  endfunction

endclass: ualink_dl_tb_link

`endif // UALINK_DL_TB_LINK_SV
