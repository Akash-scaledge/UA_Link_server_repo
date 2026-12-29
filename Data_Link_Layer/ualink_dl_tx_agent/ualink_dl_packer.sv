`ifndef UALINK_DL_PACKER_SV
`define UALINK_DL_PACKER_SV

// ----------------------------------------------------------------------------
// TL Flits -> DL Flits (spec 6.3.4, Figure 6-5)
//
//   A segment takes two ticks. On each tick at most one TL Flit is taken:
//     tick 1: TL Flit[0]. If none is waiting, the rest of the first half segment
//             stays zero.
//     tick 2: TL Flit[1], if a sector is free. If none is waiting, the rest of the
//             segment stays zero.
//   What does not fit is carried into the next segment, also across DL Flits.
//
//   Release 1 mode: the packer runs its own thread and also writes the flit header
//   and the CRC. Nothing is sent while there is neither a TL Flit nor carry-over.
//   Release 2 mode (cfg.llr_enable): ualink_dl_slot_engine calls build_payload();
//   header and CRC are added when the flit is sent (ualink_dl_tx_ctrl).
//   DL messages (alternative sectors) follow in Release 3.
// ----------------------------------------------------------------------------
class ualink_dl_packer extends ualink_dl_worker;

  `uvm_component_utils(ualink_dl_packer)

  uvm_get_peek_port #(ualink_dl_tl_flit) in_port;
  uvm_analysis_port #(ualink_dl_flit)    dl_ap;

  protected bit [31:0] m_carry[$];      // sectors that did not fit yet
  protected bit [8:0]  m_seq_no = 1;    // of the next payload flit

  // statistics
  int unsigned n_tl_flits;
  int unsigned n_dl_flits;

  function new(string name = "ualink_dl_packer", uvm_component parent = null);
    super.new(name, parent);
    in_port = new("in_port", this);
    dl_ap   = new("dl_ap", this);
  endfunction

  virtual function void clear_state();
    super.clear_state();
    m_carry.delete();
    m_seq_no = 1;
  endfunction

  virtual function bit is_idle();
    return super.is_idle() && m_carry.size() == 0;
  endfunction

  virtual task run_phase(uvm_phase phase);
    if (!cfg.llr_enable) super.run_phase(phase);
  endtask

  // Packs the payload of one DL Flit in exactly one flit time. filled = 0 when there
  // was neither a TL Flit nor carry-over; the flit is then not to be used.
  // n_ended counts the TL Flits whose last sector is in this DL Flit.
  virtual task build_payload(output ualink_dl_flit flit, output bit filled, output int unsigned n_ended);
    int unsigned n_before = n_tl_flits;
    bit          carry_in = (m_carry.size() > 0);
    m_busy = carry_in;                                    // place() sets it as well
    flit   = ualink_dl_flit::type_id::create("dl_flit");
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) build_segment(flit, seg);
    m_busy = 0;
    n_ended = n_tl_flits - n_before + carry_in;           // started or continued here
    filled  = (n_ended > 0);
    if (m_carry.size() > 0) n_ended--;                    // goes on in the next DL Flit
    if (filled) begin
      flit.id = n_dl_flits;
      n_dl_flits++;
    end
  endtask

  virtual task main_loop();
    ualink_dl_tl_flit next_flit;
    ualink_dl_flit    flit;
    forever begin
      if (m_carry.size() == 0) in_port.peek(next_flit);   // wait, do not take it yet
      m_busy = 1;
      build_flit(flit);
      `uvm_info("DL_TX", flit.convert2string(), UVM_HIGH)
      dl_ap.write(flit);
      m_busy = 0;
    end
  endtask

  protected virtual task build_flit(output ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr;

    flit = ualink_dl_flit::type_id::create("dl_flit");    // all bytes are 0
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) build_segment(flit, seg);

    hdr         = '0;
    hdr.op      = UALINK_DL_OP_ORIGINAL;
    hdr.payload = 1'b1;
    hdr.seq_no  = m_seq_no;
    flit.set_hdr(hdr);
    flit.set_crc(flit.calc_crc());

    flit.id  = n_dl_flits;
    m_seq_no = ualink_dl_next_seq(m_seq_no);
    n_dl_flits++;
  endtask

  protected virtual task build_segment(ualink_dl_flit flit, int seg);
    ualink_dl_seg_hdr_t hdr = '0;
    ualink_dl_tl_flit   tl;
    int                 used = 0;         // sectors of this segment already allocated
    bit                 first_half_full;

    while (m_carry.size() > 0) begin
      flit.set_sector(ualink_dl_seg_first(seg) + used, m_carry.pop_front());
      used++;
    end

    // tick 1. The first half can only be full here with an alternative sector plus
    // 15 sectors of carry-over; the next TL Flit is then TL Flit[0] on tick 2.
    first_half_full = (used >= UALINK_DL_HALF_SEGMENT);
    if (!first_half_full) begin
      if (in_port.try_get(tl)) begin
        hdr.tl0_present = 1'b1;
        hdr.tl0_msg     = tl.msg;
        place(flit, seg, tl, used);
      end
      else used = UALINK_DL_HALF_SEGMENT;
    end
    wait_tick();

    // tick 2
    if (used < ualink_dl_seg_sectors(seg)) begin
      if (in_port.try_get(tl)) begin
        if (first_half_full) begin
          hdr.tl0_present = 1'b1;
          hdr.tl0_msg     = tl.msg;
        end
        else begin
          hdr.tl1_present = 1'b1;
          hdr.tl1_msg     = tl.msg;
        end
        place(flit, seg, tl, used);
      end
    end
    wait_tick();

    flit.set_seg_hdr(seg, hdr);
  endtask

  // Puts the sectors of a TL Flit into the segment, the rest into the carry-over.
  protected function void place(ualink_dl_flit flit, int seg, ualink_dl_tl_flit tl, ref int used);
    for (int k = 0; k < UALINK_DL_TL_SECTORS; k++) begin
      if (used < ualink_dl_seg_sectors(seg)) begin
        flit.set_sector(ualink_dl_seg_first(seg) + used, tl.data[32*k +: 32]);
        used++;
      end
      else m_carry.push_back(tl.data[32*k +: 32]);
    end
    n_tl_flits++;
    m_busy = 1;
  endfunction

  protected task wait_tick();
    #(cfg.tick_ps * 1ps);
  endtask

endclass: ualink_dl_packer

`endif // UALINK_DL_PACKER_SV
