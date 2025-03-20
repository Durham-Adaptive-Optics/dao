#!/usr/bin/env python
# encoding: utf-8

import os
import subprocess
from waflib import Context

def options(opt):
    opt.load('compiler_c compiler_cxx')

def configure(conf):
    env = os.environ.get('DAOROOT', os.path.join(conf.path.abspath(), 'install'))
    conf.msg('Using DAOROOT', env)

    # Set DAOROOT in the environment
    os.environ['DAOROOT'] = env

    # Configure daoBase
    conf.start_msg("Configuring daoBase")
    subprocess.run(["waf", "configure", f"--prefix={env}"], cwd="daoBase", check=True)
    conf.end_msg("daoBase configured")

    # Configure daoTools
    conf.start_msg("Configuring daoTools")
    subprocess.run(["waf", "configure", f"--prefix={env}"], cwd="daoTools", check=True)
    conf.end_msg("daoTools configured")

def build(bld):
    # Build daoBase
    bld.start_msg("Building daoBase")
    subprocess.run(["waf", "build"], cwd="daoBase", check=True)
    bld.end_msg("daoBase built")

    # Install daoBase
    bld.start_msg("Installing daoBase")
    subprocess.run(["waf", "install"], cwd="daoBase", check=True)
    bld.end_msg("daoBase installed")

    # Build daoTools
    bld.start_msg("Building daoTools")
    subprocess.run(["waf", "build"], cwd="daoTools", check=True)
    bld.end_msg("daoTools built")

    # Install daoTools
    bld.start_msg("Installing daoTools")
    subprocess.run(["waf", "install"], cwd="daoTools", check=True)
    bld.end_msg("daoTools installed")

