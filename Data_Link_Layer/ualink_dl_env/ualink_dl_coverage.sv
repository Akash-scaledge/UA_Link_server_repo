`ifndef UALINK_DL_COVERAGE_SV
`define UALINK_DL_COVERAGE_SV

// ----------------------------------------------------------------------------
// Functional coverage of one endpoint: how the transmitted DL Flits were packed
// and what the receive checks found.
// ----------------------------------------------------------------------------
class ualink_dl_coverage extends uvm_subscriber #(ualink_dl_flit);

  `uvm_component_utils(ualink_dl_coverage)

  // sampled values
  protected int                   m_seg;
  protected ualink_dl_seg_hdr_t   m_hdr;
  protected int                   m_carry_in;    // sectors carried into the segment
  protected bit [8:0]             m_seq_no;
  protected ualink_dl_rx_result_e m_rx;

  protected int                   m_carry;

  covergroup cg_segment;
    option.per_instance = 1;
    cp_seg:   coverpoint m_seg { bins seg[] = {[0:4]}; }
    cp_start: coverpoint {m_hdr.tl1_present, m_hdr.tl0_present} {
      bins none = {0};  bins only_tl0 = {1};  bins only_tl1 = {2};  bins both = {3};
    }
    cp_carry: coverpoint m_carry_in { bins len[] = {[0:15]}; }
    cp_msg0:  coverpoint m_hdr.tl0_msg iff (m_hdr.tl0_present);
    cp_msg1:  coverpoint m_hdr.tl1_msg iff (m_hdr.tl1_present);
    x_seg_start: cross cp_seg, cp_start;
  endgroup

  covergroup cg_flit;
    option.per_instance = 1;
    cp_seq: coverpoint m_seq_no {
      bins first = {1};  bins middle = {[2:510]};  bins last = {511};
      bins wrap  = (511 => 1);
    }
  endgroup

  covergroup cg_rx;
    option.per_instance = 1;
    cp_result: coverpoint m_rx {
      bins good    = {UALINK_DL_RX_GOOD};
      bins bad_crc = {UALINK_DL_RX_BAD_CRC};
      bins bad_hdr = {UALINK_DL_RX_BAD_HDR};
      bins bad_seq = {UALINK_DL_RX_BAD_SEQ};
      bins nop     = {UALINK_DL_RX_NOP};
      bins dropped = {UALINK_DL_RX_DROPPED};
    }
  endgroup

  function new(string name = "ualink_dl_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_segment = new();
    cg_flit    = new();
    cg_rx      = new();
  endfunction

  virtual function void reset();
    m_carry = 0;
  endfunction

  virtual function void write(ualink_dl_flit t);
    ualink_dl_flit_hdr_t hdr = t.get_hdr();
    if (!hdr.payload) return;                 // a NOP Flit has no segments (Release 2)
    if (!t.is_command()) begin                // a Command Flit has only three bits of it
      m_seq_no = hdr.seq_no;
      cg_flit.sample();
    end
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) begin
      int used;
      m_seg      = seg;
      m_hdr      = t.get_seg_hdr(seg);
      m_carry_in = m_carry;
      cg_segment.sample();
      // carry-over into the next segment
      used = m_carry + (m_hdr.alt_sector ? 1 : 0);
      if (m_hdr.tl0_present)                   used += UALINK_DL_TL_SECTORS;
      else if (used < UALINK_DL_HALF_SEGMENT)  used  = UALINK_DL_HALF_SEGMENT;
      if (m_hdr.tl1_present)                   used += UALINK_DL_TL_SECTORS;
      m_carry = used - ualink_dl_seg_sectors(seg);
      if (m_carry < 0) m_carry = 0;
    end
  endfunction

  virtual function void sample_rx(ualink_dl_rx_result_e result);
    m_rx = result;
    cg_rx.sample();
  endfunction

endclass: ualink_dl_coverage

`endif // UALINK_DL_COVERAGE_SV
