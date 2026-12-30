`ifndef UALINK_UPLI_ERR_INJECTOR_SV
`define UALINK_UPLI_ERR_INJECTOR_SV

// Candidate = what trigger counts
typedef enum {
  UPLI_INJ_PARITY,         // inverts parity_sig                   candidate: beat or credit release with it
  UPLI_INJ_POISON,         // sets OrigDataError / RdRspDataError  candidate: data beat
  UPLI_INJ_DATA_BIT,       // inverts data bit bit_no              candidate: data beat
  UPLI_INJ_BAD_OFFSET,     // *Offset + 1                          candidate: data beat
  UPLI_INJ_NO_LAST,        // *Last stays 0                        candidate: last data beat
  UPLI_INJ_BAD_STATUS,     // *Status = status                     candidate: response
  UPLI_INJ_BAD_TAG,        // *Tag ^ tag_xor                       candidate: Request or response
  UPLI_INJ_DROP,           // never sent                           candidate: Request or response
  UPLI_INJ_LOSE_CREDIT,    // one credit less                      candidate: release on credit_ch, port 0
  UPLI_INJ_EXTRA_CREDIT    // one credit too many                  candidate: the same, up to 3 credits
} upli_inj_e;

// ----------------------------------------------------------------------------
// ualink_upli_err_injector : sends one kind of error from a UPLI driver.
//
//   inj = ualink_upli_err_injector::type_id::create("inj");
//   ualink_upli_orig_drv_cbs::add(agent.orig_driver, inj);
//   inj.kind = UPLI_INJ_POISON;
//   inj.trigger.arm(3);              // the third data beat from now on
// ----------------------------------------------------------------------------
class ualink_upli_err_injector extends ualink_upli_callback;

  `uvm_object_utils(ualink_upli_err_injector)

  upli_inj_e         kind;
  ualink_err_trigger trigger;

  // details of the error
  upli_parity_e      parity_sig = UPLI_PAR_REQ;
  int                beat_no    = -1;       // only this beat of a burst, -1 = every beat
  int unsigned       bit_no     = 0;
  bit [3:0]          status     = 4'h2;     // Target Abort
  bit [10:0]         tag_xor    = 11'h400;
  upli_credit_ch_e   credit_ch  = UPLI_CREDIT_REQ;

  // [cov] what was really injected
  covergroup cg_inj with function sample(upli_inj_e what, bit on_rd_rsp);
    type_option.merge_instances = 1;
    cp_inj: coverpoint {on_rd_rsp, what[3:0]} {
      bins PARITY      = {{1'b0, 4'(UPLI_INJ_PARITY)}};       bins POISON      = {{1'b0, 4'(UPLI_INJ_POISON)}};
      bins RD_POISON   = {{1'b1, 4'(UPLI_INJ_POISON)}};       bins DATA_BIT    = {{1'b0, 4'(UPLI_INJ_DATA_BIT)}};
      bins RD_DATA_BIT = {{1'b1, 4'(UPLI_INJ_DATA_BIT)}};     bins BAD_OFFSET  = {{1'b0, 4'(UPLI_INJ_BAD_OFFSET)}};
      bins NO_LAST     = {{1'b0, 4'(UPLI_INJ_NO_LAST)}};      bins BAD_STATUS  = {{1'b0, 4'(UPLI_INJ_BAD_STATUS)}};
      bins BAD_TAG     = {{1'b0, 4'(UPLI_INJ_BAD_TAG)}};      bins DROP        = {{1'b0, 4'(UPLI_INJ_DROP)}};
      bins LOSE_CREDIT = {{1'b0, 4'(UPLI_INJ_LOSE_CREDIT)}};  bins EXTRA_CREDIT = {{1'b0, 4'(UPLI_INJ_EXTRA_CREDIT)}};
    }
  endgroup

  function new(string name = "ualink_upli_err_injector");
    super.new(name);
    cg_inj  = new();
    trigger = new("trigger");
  endfunction

  // on_rd_rsp counts only for errors that have a bin for each data channel
  protected virtual function void note(uvm_component drv, string what, bit on_rd_rsp = 0);
    cg_inj.sample(kind, on_rd_rsp && (kind inside {UPLI_INJ_POISON, UPLI_INJ_DATA_BIT}));
    `uvm_info("UPLI_INJ", $sformatf("%s: %s, %s", drv.get_full_name(), kind.name(), what), UVM_LOW)
  endfunction

  protected function string id_s(ualink_upli_transaction x);
    if (x.wr_rsp_vld) return $sformatf("WrRsp Tag=0x%03h", x.wr_rsp_tag);
    if (x.rd_rsp_vld) return $sformatf("RdRsp Tag=0x%03h", x.rd_rsp_tag);
    return $sformatf("Request Cmd=0x%02h Tag=0x%03h", x.req_cmd, x.req_tag);
  endfunction

  virtual function void pre_queue(uvm_component drv, ualink_upli_transaction xact, ref bit drop);
    if (kind != UPLI_INJ_DROP || drop || !trigger.fire()) return;
    drop = 1;
    note(drv, id_s(xact));
  endfunction

  virtual function void pre_drive(uvm_component drv, ualink_upli_transaction xact);
    bit is_rsp = xact.wr_rsp_vld || xact.rd_rsp_vld;
    case (kind)
      UPLI_INJ_BAD_STATUS: begin
        if (!is_rsp || !trigger.fire()) return;
        note(drv, $sformatf("%s, status 0x%0h", id_s(xact), status));
        if (xact.wr_rsp_vld) xact.wr_rsp_status = status;
        else                 xact.rd_rsp_status = status;
      end
      UPLI_INJ_BAD_TAG: begin
        if (!trigger.fire()) return;
        note(drv, $sformatf("%s, tag bits 0x%03h inverted", id_s(xact), tag_xor));
        if (xact.wr_rsp_vld)      xact.wr_rsp_tag = xact.wr_rsp_tag ^ tag_xor;
        else if (xact.rd_rsp_vld) xact.rd_rsp_tag = xact.rd_rsp_tag ^ tag_xor;
        else                      xact.req_tag    = xact.req_tag    ^ tag_xor;
      end
      default: ;
    endcase
  endfunction

  virtual function void pre_data_beat(uvm_component drv, ualink_upli_transaction xact, ualink_upli_data_beat beat);
    if (!(kind inside {UPLI_INJ_POISON, UPLI_INJ_DATA_BIT, UPLI_INJ_BAD_OFFSET, UPLI_INJ_NO_LAST})) return;
    if (beat_no >= 0 && int'(beat.index) != beat_no) return;
    if (kind == UPLI_INJ_NO_LAST && !beat.last) return;
    if (!trigger.fire()) return;
    note(drv, $sformatf("%s, beat %0d", id_s(xact), beat.index), beat.is_rd_rsp);
    case (kind)
      UPLI_INJ_POISON:     beat.data_error = 1;
      UPLI_INJ_DATA_BIT:   beat.data       = beat.data ^ (512'b1 << bit_no);
      UPLI_INJ_BAD_OFFSET: beat.offset     = beat.offset + 1;
      default:             beat.last       = 0;
    endcase
  endfunction

  virtual function void pre_parity(uvm_component drv, upli_parity_e sig, ref bit invert);
    if (kind != UPLI_INJ_PARITY || sig != parity_sig || !trigger.fire()) return;
    invert = !invert;
    note(drv, ualink_upli_common::parity_name(sig));
  endfunction

  virtual function void pre_credit(uvm_component drv, upli_credit_ch_e ch, ualink_upli_credit_beat credit);
    if (!(kind inside {UPLI_INJ_LOSE_CREDIT, UPLI_INJ_EXTRA_CREDIT})) return;
    if (ch != credit_ch || !credit.vld[0]) return;
    if (kind == UPLI_INJ_EXTRA_CREDIT && credit.num[0] == 3) return;    // no room in *Num
    if (!trigger.fire()) return;
    note(drv, $sformatf("%s, %0d credit(s) were due", ch.name(), credit.num[0] + 1));
    if (kind == UPLI_INJ_EXTRA_CREDIT) credit.num[0] = credit.num[0] + 1;
    else if (credit.num[0] > 0)        credit.num[0] = credit.num[0] - 1;
    else                               credit.vld[0] = 0;
  endfunction

endclass: ualink_upli_err_injector

`endif // UALINK_UPLI_ERR_INJECTOR_SV
