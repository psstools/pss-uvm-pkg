# Configuration file for the Sphinx documentation builder.

project = 'pss-uvm-pkg'
copyright = '2026, Matthew Ballance'
author = 'Matthew Ballance'

# `pss` listings are highlighted by pygments-pss, which registers itself.
extensions = ['myst_parser']
myst_heading_anchors = 3

# The design notes are for maintainers; they are not part of the site.
exclude_patterns = ['_build', 'Thumbs.db', '.DS_Store', 'design']

html_theme = 'furo'
html_baseurl = 'https://psstools.github.io/pss-uvm-pkg/'
