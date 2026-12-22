# pss-uvm-pkg architecture

This package provides utilities that help PSS to interact with UVM 
environments. We'll use it with pssc, but want it to also work with
other tools.

The initial version deals with two main tasks:
- component (eg sequencer) lookup during component-tree initialization
- chandle <-> class mapping and lifecycle
- representing UVM structures in PSS

## Chandle/Class Mapping and Lifecycle
The package manages a map of chandle:class-handle and class-handle:chandle. 

A base interface class is used:

interface class chandle_if;
endinterface

A wrapper class allows users to store their own:

class chandle_wrap #(type T=int) implements chandle_if;
  typedef chandle_wrap #(T) this_t;
  T val;

  static function this_t from_chandle(chandle c);
    // lookup in package map
    // cast and return
  endfunction

endclass

The package provides utilities for mapping. Holding a class
handle in the map ensures its lifetime.


## Representing UVM structures

// Many functions will be provided in both solve and target flavors
// to allow them to be used in both phases. 
import solve function chandle pss_uvm_pkg_find_component_s(string fullname);
import target function chandle pss_uvm_pkg_find_component_t(string fullname);

import solve function chandle pss_uvm_pkg_get_config_int_s(string fullname);
import target function chandle pss_uvm_pkg_get_config_int_t(string fullname);

import solve function chandle pss_uvm_pkg_get_config_str_s(string fullname);
import target function chandle pss_uvm_pkg_get_config_str_t(string fullname);

component uvm_component_c {
    string fullname = "uvm_top";
    chandle component_h;

    exec init_up {
        component_h = pss_uvm_pkg_find_s(fullname);
    }
}

Specific uvm components should be instanced as follows:

component my_uvm_test_c extends uvm_component_c {
    seqr_c s1;
    seqr_c s2;

    exec init_down {
        s1.fullname = fullname + ".s1";
        s2.fullname = fullname + ".s2";
    }
}

Leaf components can also be plain uvm_component_c types:

component my_uvm_test_c extends uvm_component_c {
    uvm_component_c s1;
    uvm_component_c s2;

    exec init_down {
        s1.fullname = fullname + ".s1";
        s2.fullname = fullname + ".s2";
    }
}


