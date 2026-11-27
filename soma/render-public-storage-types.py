#!/usr/bin/env python3
"""Compatibility command: publish the complete unit through native Soma.

Ordering lives in soma-units.toml; this command contains no OCaml fragments,
region boundaries or assembly recipe.
"""
import unit_layout

if __name__ == '__main__':
    unit_layout.main(['kernel', 'shell'])
