#!/usr/bin/env python
# encoding: utf-8

import os
from waflib import Context

def options(opt):
    opt.load('compiler_c compiler_cxx')

def configure(conf):
    env = os.environ.get('DAOROOT', os.path.join(conf.path.abspath(), 'install'))
    conf.msg('Using DAOROOT', env)

    # Configure daoBase
    conf.start_msg("Configuring daoBase")
    conf.recurse('daoBase', 'configure', extra_vars={'DAOROOT': env})
    conf.end_msg("daoBase configured")

    # Configure daoTools
    conf.start_msg("Configuring daoTools")
    conf.recurse('daoTools', 'configure', extra_vars={'DAOROOT': env})
    conf.end_msg("daoTools configured")

def build(bld):
    # Build daoBase
    bld.start_msg("Building daoBase")
    bld.recurse('daoBase', 'build')
    bld.end_msg("daoBase built")

    # Install daoBase
    bld.start_msg("Installing daoBase")
    bld.recurse('daoBase', 'install')
    bld.end_msg("daoBase installed")

    # Build daoTools
    bld.start_msg("Building daoTools")
    bld.recurse('daoTools', 'build')
    bld.end_msg("daoTools built")

    # Install daoTools
    bld.start_msg("Installing daoTools")
    bld.recurse('daoTools', 'install')
    bld.end_msg("daoTools installed")

