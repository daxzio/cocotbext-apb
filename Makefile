SIM?=icarus
PYTHON?=python
# Virtualenv used by the XSim helpers below (cocotb >= 2.0 + cocotb-vivado).
VENV?=venv.2.0.0
VENV_PYTHON:=$(VENV)/bin/python
ifeq ($(SIM),xsim)
ifneq ($(wildcard $(VENV_PYTHON)),)
PYTHON:=$(VENV_PYTHON)
export PYTHON
endif
endif
# Absolute form so per-suite sub-makes (cwd = tests/<suite>) can use the same
# interpreter the caller named relative to the repo root. A bare command name
# like `python` is passed through for normal PATH lookup. abspath, not
# realpath: a venv's bin/python is a symlink to the system interpreter and
# resolving it would silently leave the venv.
PYTHON_ABS:=$(if $(findstring /,$(PYTHON)),$(abspath $(PYTHON)),$(PYTHON))
export PYTHON_ABS

default: verilog vhdl

verilog:
	cd tests/test_basic ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_basic_64 ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_device ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_device_noenable ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_device_noprot ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_device_noslverr ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_device_nostrb ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_slverr ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_multi_device ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_poll ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_timing ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_addrmap ; make clean sim WAVES=0 RDL_ARGS="-P REGWIDTH=8" && ../rtlflo/combine_results.py
	cd tests/test_addrmap ; make clean sim WAVES=0 RDL_ARGS="-P REGWIDTH=16" && ../rtlflo/combine_results.py
	cd tests/test_addrmap ; make clean sim WAVES=0 RDL_ARGS="-P REGWIDTH=32" && ../rtlflo/combine_results.py
	cd tests/test_interface ; make clean sim WAVES=0 && ../rtlflo/combine_results.py
	cd tests/test_interface_noenable ; make clean sim WAVES=0 && ../rtlflo/combine_results.py

vhdl:
	# VHDL tests would go here if any are added

# Same suites as `verilog`, with the simulator selected by SIM. `make sim`
# alone is Icarus; SIM=xsim routes every suite through the Vivado XSim shim
# (tests/rtlflo/xsim_helper.mak, driven by tests/xsim_make.py). Needs
# cocotb-vivado and Vivado's settings64.sh sourced.
sim: verilog

# Vivado XSim target. Needs cocotb-vivado (pip install cocotb-vivado), cocotb
# >= 2.0, and Vivado's settings64.sh sourced (xvlog/xelab on PATH). Runs the
# same suites as `verilog`, one pytest test per suite; VIVADO_ARGS is passed
# through to pytest (-k, --log-cli-level, ...). e.g.
#   make vivado PYTHON=venv.2.0.0/bin/python VIVADO_ARGS="-k basic"
vivado:
	COCOTB_VIVADO=1 $(PYTHON) -m pytest tests/test_vivado.py -v $(VIVADO_ARGS)

# One-shot XSim smoke test (tests/test_basic). Source Vivado settings64.sh first.
.PHONY: xsim
xsim:
	cd tests/test_basic && $(MAKE) clean sim SIM=xsim WAVES=0 \
		PYTHON=$(abspath $(VENV_PYTHON)) PYTHON_ABS=$(abspath $(VENV_PYTHON))

# Create $(VENV) if needed and install cocotb >= 2.0, cocotb-vivado, and this package.
.PHONY: venv-xsim
venv-xsim:
	@test -x $(VENV_PYTHON) || $(PYTHON) -m venv $(VENV)
	$(VENV_PYTHON) -m pip install --upgrade pip
	$(VENV_PYTHON) -m pip install 'cocotb>=2.0' cocotb-vivado
	$(VENV_PYTHON) -m pip install -e .

lint:
	pyflakes cocotbext
	ruff check cocotbext

mypy:
	mypy cocotbext

format:
	black cocotbext tests

checks: format lint mypy

dist:
	rm -rf MANIFEST
	rm -rf CHANGELOG.txt
	python setup.py sdist

pre-commit:
	pre-commit run --all-files

GIT_TAG?=0.0.1
VERSION_FILE?=`find cocotbext -name version.py`
release:
	echo "Release v${GIT_TAG}"
# 	@grep -Po '\d\.\d\.\d' cocotbext/jtag/version.py
	git tag v${GIT_TAG} || { echo "make release GIT_TAG=0.0.5"; git tag ; exit 1; }
	echo "__version__ = \"${GIT_TAG}\"" > ${VERSION_FILE}
	git add ${VERSION_FILE}
	git commit --allow-empty -m "Update to version ${GIT_TAG}"
	git tag -f v${GIT_TAG}
	git push && git push --tags

git_align:
	mkdir -p repos
	cd repos ; git clone git@github.com:daxzio/rtlflo.git 2> /dev/null || (cd rtlflo ; git pull)
	rsync -artu --exclude .git repos/rtlflo/ tests/rtlflo
	rsync -artu --exclude .git tests/rtlflo/ repos/rtlflo
