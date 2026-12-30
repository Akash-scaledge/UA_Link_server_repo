`ifndef UALINK_DL_ERR_INJECTOR_SV
`define UALINK_DL_ERR_INJECTOR_SV

typedef enum {
  UALINK_DL_INJ_CRC,          // bits mask of byte byte_no inverted, so the CRC is wrong
  UALINK_DL_INJ_DROP,         // the flit is lost
  UALINK_DL_INJ_BAD_SEQ,      // Explicit Flit with a wrong sequence number, good CRC
  UALINK_DL_INJ_BAD_OP,       // reserved op code 111, good CRC
  UALINK_DL_INJ_TL_FLIT_BIT   // receiving side: bit bit_no of a TL Flit inverted on its way to the TL
} ualink_dl_inj_e;

// ----------------------------------------------------------------------------
// ualink_dl_err_injector : one kind of error on the DL Flits that an endpoint sends, or
//   (TL_FLIT_BIT) on the TL Flits that it delivers.
//   trigger counts the DL Flits that sel allows (BAD_SEQ: only Explicit ones of them), or
//   the TL Flits.
//
//   inj = ualink_dl_err_injector::type_id::create("inj");
//   ualink_dl_cbs::add(dl_a, inj);
//   inj.kind = UALINK_DL_INJ_CRC;
//   inj.trigger.arm(2, 3);           // the second, third and fourth payload flit
// ----------------------------------------------------------------------------
class ualink_dl_err_injector extends ualink_dl_callback;

  `uvm_object_utils(ualink_dl_err_injector)

  typedef enum { SEL_PAYLOAD, SEL_NOP, SEL_ACK, SEL_REQUEST, SEL_ANY } sel_e;

  ualink_dl_inj_e    kind;
  sel_e              sel = SEL_PAYLOAD;
  ualink_err_trigger trigger;

  // details of the error
  int unsigned       byte_no = 100;         // 0 to 639
  bit [7:0]          mask    = 8'h01;
  int unsigned       bit_no  = 0;           // TL_FLIT_BIT: 0 to 511
  int unsigned       seq_add = 5;           // BAD_SEQ: 1 to 510 more than the right number

  function new(string name = "ualink_dl_err_injector");
    super.new(name);
    trigger = new("trigger");
  endfunction

  protected virtual function bit is_candidate(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    if (kind == UALINK_DL_INJ_TL_FLIT_BIT) return 0;
    if (kind == UALINK_DL_INJ_BAD_SEQ && flit.is_command()) return 0;
    case (sel)
      SEL_PAYLOAD: return hdr.payload;
      SEL_NOP:     return !hdr.payload;
      SEL_ACK:     return hdr.op == UALINK_DL_OP_ACK;
      SEL_REQUEST: return hdr.op == UALINK_DL_OP_REQUEST;
      default:     return 1;
    endcase
  endfunction

  virtual function void pre_send_flit(uvm_component dl, ualink_dl_flit flit, ref bit drop);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    if (drop || !is_candidate(flit) || !trigger.fire()) return;
    `uvm_info("DL_INJ", $sformatf("%s: %s, %s", dl.get_full_name(), kind.name(), flit.convert2string()), UVM_LOW)
    case (kind)
      UALINK_DL_INJ_CRC:  flit.raw[byte_no] = flit.raw[byte_no] ^ mask;
      UALINK_DL_INJ_DROP: drop = 1;
      UALINK_DL_INJ_BAD_SEQ: begin
        hdr.seq_no = 9'((int'(hdr.seq_no) - 1 + seq_add) % UALINK_DL_SEQ_MAX + 1);
        flit.set_hdr(hdr);
      end
      UALINK_DL_INJ_BAD_OP: begin
        hdr.op = 3'b111;
        flit.set_hdr(hdr);
      end
      default: ;
    endcase
    if (kind != UALINK_DL_INJ_CRC) flit.set_crc(flit.calc_crc());
  endfunction

  virtual function void pre_deliver_tl_flit(uvm_component dl, ualink_dl_tl_flit flit, ref bit drop);
    if (kind != UALINK_DL_INJ_TL_FLIT_BIT || drop || !trigger.fire()) return;
    `uvm_info("DL_INJ", $sformatf("%s: %s, bit %0d of %s", dl.get_full_name(), kind.name(), bit_no,
                                  flit.convert2string()), UVM_LOW)
    flit.data = flit.data ^ (512'b1 << bit_no);
  endfunction

endclass: ualink_dl_err_injector

`endif // UALINK_DL_ERR_INJECTOR_SV
