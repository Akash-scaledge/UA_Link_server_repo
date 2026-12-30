`ifndef UALINK_TL_ERR_INJECTOR_SV
`define UALINK_TL_ERR_INJECTOR_SV

// Candidate = what trigger counts
typedef enum {
  TL_INJ_FLIT_BIT,       // inverts bit bit_no of a FLIT             candidate: FLIT
  TL_INJ_DROP_FLIT,      // a FLIT is lost                           candidate: FLIT
  TL_INJ_BAD_FTYPE,      // field type of sector 7 = 0xF             candidate: packet
  TL_INJ_BAD_CMD,        // reserved command 0x00                    candidate: request without data
  TL_INJ_BAD_STATUS,     // STATUS = status                          candidate: response
  TL_INJ_BAD_TAG,        // TAG ^ tag_xor                            candidate: packet
  TL_INJ_POISON,         // Poisoned Data in place of beat beat_no   candidate: packet with this beat
  TL_INJ_DATA_BIT,       // inverts data bit bit_no of beat beat_no  candidate: packet with this beat
  TL_INJ_DROP_PACKET,    // never sent                               candidate: packet
  TL_INJ_LOSE_CREDITS    // a NOP in place of returned credits       candidate: FLIT that returns credits
} tl_inj_e;

// ----------------------------------------------------------------------------
// ualink_tl_err_injector : sends one kind of error from the TL transmitter.
//
//   inj = ualink_tl_err_injector::type_id::create("inj");
//   ualink_tl_tx_cbs::add(tl_env.tl_core.tx_transactor, inj);
//   inj.kind = TL_INJ_POISON;
//   inj.trigger.arm();               // the next packet with data
// ----------------------------------------------------------------------------
class ualink_tl_err_injector extends ualink_tl_callback;

  `uvm_object_utils(ualink_tl_err_injector)

  tl_inj_e           kind;
  ualink_err_trigger trigger;

  // details of the error
  int unsigned       bit_no  = 0;           // of the FLIT (0..511) or of the data beat
  int unsigned       beat_no = 0;
  bit [3:0]          status  = 4'h2;        // Target Abort
  bit [10:0]         tag_xor = 11'h400;

  protected bit m_in_packet;                // between pre_encode and post_send_packet
  protected bit m_bad_ftype;                // for the first FLIT of this packet

  function new(string name = "ualink_tl_err_injector");
    super.new(name);
    trigger = new("trigger");
  endfunction

  protected virtual function void note(uvm_component tx, string what);
    `uvm_info("TL_INJ", $sformatf("%s: %s, %s", tx.get_full_name(), kind.name(), what), UVM_LOW)
  endfunction

  virtual function void pre_send_packet(uvm_component tx, ualink_tl_packet p, ref bit drop);
    if (kind != TL_INJ_DROP_PACKET || drop || !trigger.fire()) return;
    drop = 1;
    note(tx, p.convert2string());
  endfunction

  protected virtual function bit is_candidate(ualink_tl_packet p);
    case (kind)
      TL_INJ_BAD_FTYPE, TL_INJ_BAD_TAG: return 1;
      TL_INJ_BAD_CMD:                   return !p.is_rsp() && p.data_beats() == 0;
      TL_INJ_BAD_STATUS:                return p.is_rsp();
      TL_INJ_POISON, TL_INJ_DATA_BIT:   return beat_no < p.data_beats() && beat_no < p.data.size();
      default:                          return 0;
    endcase
  endfunction

  virtual function void pre_encode(uvm_component tx, ualink_tl_packet p);
    m_in_packet = 1;
    if (!is_candidate(p) || !trigger.fire()) return;
    note(tx, p.convert2string());
    case (kind)
      TL_INJ_BAD_FTYPE:  m_bad_ftype      = 1;
      TL_INJ_BAD_CMD:    p.req.cmd        = 6'h00;
      TL_INJ_BAD_STATUS: p.rsp.status     = status;
      TL_INJ_POISON:     p.poison         = p.poison | (4'b1 << beat_no);
      TL_INJ_DATA_BIT:   p.data[beat_no]  = p.data[beat_no] ^ (512'b1 << bit_no);
      default:
        if (p.is_rsp())  p.rsp.tag        = p.rsp.tag ^ tag_xor;
        else             p.req.tag        = p.req.tag ^ tag_xor;
    endcase
  endfunction

  virtual function void pre_send_flit(uvm_component tx, ualink_tl_transaction flit, ref bit drop);
    if (m_bad_ftype) begin
      flit.data_64B[0][255:252] = 4'hF;
      m_bad_ftype = 0;
      return;
    end
    case (kind)
      TL_INJ_FLIT_BIT: begin
        if (!trigger.fire()) return;
        flit.data_64B[0] = flit.data_64B[0] ^ (512'b1 << bit_no);
        note(tx, $sformatf("bit %0d", bit_no));
      end
      TL_INJ_DROP_FLIT: begin
        if (drop || !trigger.fire()) return;
        drop = 1;
        note(tx, $sformatf("msg=%02b 0x%0128h", flit.msg_ind, flit.data_64B[0]));
      end
      TL_INJ_LOSE_CREDITS: begin
        // Outside of a packet: a flow control half-flit, or a message such as Initial
        // Credit Release Complete, which must not get lost here.
        if (m_in_packet || flit.msg_ind != 0 || flit.data_64B[0] == 0 || !trigger.fire()) return;
        note(tx, $sformatf("0x%064h", flit.data_64B[0][255:0]));
        flit.data_64B[0] = '0;
      end
      default: ;
    endcase
  endfunction

  virtual function void post_send_packet(uvm_component tx, ualink_tl_packet p, int unsigned n_flits);
    m_in_packet = 0;
    m_bad_ftype = 0;
  endfunction

endclass: ualink_tl_err_injector

`endif // UALINK_TL_ERR_INJECTOR_SV
