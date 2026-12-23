`ifndef UALINK_DL_RX_GATE_SV
`define UALINK_DL_RX_GATE_SV

// ----------------------------------------------------------------------------
// Checks every received DL Flit and passes the good payload flits on.
//
// Release 1 limitation: after a bad flit nothing more is delivered until
// ualink_dl_env.reinit(). There is no replay yet, and the length of the lost
// carry-over is unknown, so the following flits cannot be unpacked safely.
// ----------------------------------------------------------------------------
class ualink_dl_rx_gate extends ualink_dl_worker;

  `uvm_component_utils(ualink_dl_rx_gate)

  uvm_blocking_get_port #(ualink_dl_flit) in_port;
  uvm_analysis_port     #(ualink_dl_flit) good_ap;

  ualink_dl_coverage cov;               // null when coverage is off

  protected bit       m_halted;
  protected bit [8:0] m_expected_seq = 1;

  // statistics, one counter per ualink_dl_rx_result_e
  int unsigned n_good, n_nop, n_bad_crc, n_bad_hdr, n_bad_seq, n_dropped;

  function new(string name = "ualink_dl_rx_gate", uvm_component parent = null);
    super.new(name, parent);
    in_port = new("in_port", this);
    good_ap = new("good_ap", this);
  endfunction

  virtual function void clear_state();
    super.clear_state();
    m_halted       = 0;
    m_expected_seq = 1;
  endfunction

  virtual function bit is_halted();
    return m_halted;
  endfunction

  virtual task main_loop();
    ualink_dl_flit flit;
    forever begin
      in_port.get(flit);
      m_busy = 1;
      handle_flit(flit);
      m_busy = 0;
    end
  endtask

  protected virtual function ualink_dl_rx_result_e check_flit(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    if (m_halted)                          return UALINK_DL_RX_DROPPED;
    if (flit.get_crc() != flit.calc_crc()) return UALINK_DL_RX_BAD_CRC;
    if (!hdr.payload)                      return UALINK_DL_RX_NOP;
    if (hdr.op != UALINK_DL_OP_ORIGINAL || hdr.reserved_hi != 0 || hdr.reserved_lo != 0)
                                           return UALINK_DL_RX_BAD_HDR;
    if (hdr.seq_no != m_expected_seq)      return UALINK_DL_RX_BAD_SEQ;
    return UALINK_DL_RX_GOOD;
  endfunction

  protected virtual function void handle_flit(ualink_dl_flit flit);
    ualink_dl_rx_result_e result = check_flit(flit);
    if (cov != null) cov.sample_rx(result);
    case (result)
      UALINK_DL_RX_GOOD: begin
        n_good++;
        m_expected_seq = ualink_dl_next_seq(m_expected_seq);
        good_ap.write(flit);
      end
      UALINK_DL_RX_NOP:     n_nop++;
      UALINK_DL_RX_DROPPED: n_dropped++;
      UALINK_DL_RX_BAD_CRC: begin
        n_bad_crc++;
        halt("DL_RX_CRC", $sformatf("CRC error, calculated %08h, received %08h",
                                    flit.calc_crc(), flit.get_crc()), flit);
      end
      UALINK_DL_RX_BAD_HDR: begin
        n_bad_hdr++;
        halt("DL_RX_HDR", "flit header is not legal in Release 1", flit);
      end
      default: begin
        n_bad_seq++;
        halt("DL_RX_SEQ", $sformatf("sequence number %0d expected", m_expected_seq), flit);
      end
    endcase
  endfunction

  protected function void halt(string id, string reason, ualink_dl_flit flit);
    m_halted = 1;
    `uvm_error(id, $sformatf("%s; no more TL Flits are delivered until reinit. %s",
                             reason, flit.convert2string()))
  endfunction

endclass: ualink_dl_rx_gate

`endif // UALINK_DL_RX_GATE_SV
