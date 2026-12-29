`ifndef UALINK_DL_TB_CATCHER_SV
`define UALINK_DL_TB_CATCHER_SV

// Turns the errors that an error test provokes into UVM_INFO and counts them.
// All other errors still fail the test.
class ualink_dl_tb_catcher extends uvm_report_catcher;

  `uvm_object_utils(ualink_dl_tb_catcher)

  string       expected_id;
  int unsigned n_caught;

  function new(string name = "ualink_dl_tb_catcher");
    super.new(name);
  endfunction

  virtual function action_e catch();
    if (get_severity() == UVM_ERROR && get_id() == expected_id) begin
      n_caught++;
      set_severity(UVM_INFO);
      set_action(UVM_DISPLAY);
      set_message({"[expected error] ", get_message()});
    end
    return THROW;
  endfunction

endclass: ualink_dl_tb_catcher

`endif // UALINK_DL_TB_CATCHER_SV
