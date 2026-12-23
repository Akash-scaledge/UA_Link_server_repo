`ifndef UALINK_DL_UNPACKER_SV
`define UALINK_DL_UNPACKER_SV

// ----------------------------------------------------------------------------
// DL Flits -> TL Flits. The segment headers say where TL Flits start; a flit
// that does not end in its segment continues in the next one, also across DL
// Flits. The input must be free of errors and gaps (see ualink_dl_rx_gate).
// ----------------------------------------------------------------------------
class ualink_dl_unpacker extends uvm_component;

  `uvm_component_utils(ualink_dl_unpacker)

  uvm_analysis_imp  #(ualink_dl_flit, ualink_dl_unpacker) dl_imp;
  uvm_analysis_port #(ualink_dl_tl_flit)                  tl_ap;

  protected ualink_dl_tl_flit m_tl;         // being rebuilt, null when there is none
  protected int               m_filled;     // its sectors received so far

  // statistics
  int unsigned n_tl_flits;
  int unsigned n_alt_sectors;

  function new(string name = "ualink_dl_unpacker", uvm_component parent = null);
    super.new(name, parent);
    dl_imp = new("dl_imp", this);
    tl_ap  = new("tl_ap", this);
  endfunction

  virtual function void clear_state();
    m_tl     = null;
    m_filled = 0;
  endfunction

  virtual function bit is_idle();
    return m_tl == null;
  endfunction

  virtual function void write(ualink_dl_flit t);
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) unpack_segment(t, seg);
  endfunction

  protected virtual function void unpack_segment(ualink_dl_flit flit, int seg);
    ualink_dl_seg_hdr_t hdr  = flit.get_seg_hdr(seg);
    int                 used = 0;
    bit                 first_half_full;

    if (hdr.alt_sector) begin
      n_alt_sectors++;
      `uvm_warning("DL_RX_ALT", $sformatf("segment %0d has a DL message, which Release 1 ignores", seg))
      used = 1;
    end

    collect(flit, seg, used);                       // carry-over
    first_half_full = (used >= UALINK_DL_HALF_SEGMENT);

    if (hdr.tl0_present) start_tl(flit, seg, hdr.tl0_msg, used);
    else if (!first_half_full) used = UALINK_DL_HALF_SEGMENT;

    if (hdr.tl1_present) start_tl(flit, seg, hdr.tl1_msg, used);
  endfunction

  protected function void start_tl(ualink_dl_flit flit, int seg, bit [1:0] msg, ref int used);
    if (m_tl != null || used >= ualink_dl_seg_sectors(seg)) begin
      `uvm_error("DL_RX_SEG", $sformatf("segment %0d starts a TL Flit but has no free sector. %s",
                                        seg, flit.convert2string()))
      return;
    end
    m_tl     = ualink_dl_tl_flit::type_id::create("tl_flit");
    m_tl.msg = msg;
    m_filled = 0;
    collect(flit, seg, used);
  endfunction

  // Moves sectors into the current TL Flit until it or the segment is complete.
  protected function void collect(ualink_dl_flit flit, int seg, ref int used);
    if (m_tl == null) return;
    while (m_filled < UALINK_DL_TL_SECTORS && used < ualink_dl_seg_sectors(seg)) begin
      m_tl.data[32*m_filled +: 32] = flit.get_sector(ualink_dl_seg_first(seg) + used);
      m_filled++;
      used++;
    end
    if (m_filled == UALINK_DL_TL_SECTORS) begin
      ualink_dl_tl_flit done = m_tl;
      m_tl     = null;
      m_filled = 0;
      done.id  = n_tl_flits;
      n_tl_flits++;
      `uvm_info("DL_RX", done.convert2string(), UVM_HIGH)
      tl_ap.write(done);
    end
  endfunction

endclass: ualink_dl_unpacker

`endif // UALINK_DL_UNPACKER_SV
