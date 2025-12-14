#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# L1 physio-physio "PPI" wrapper (physiological-only; FSL builds INT)
#
# Assumptions:
# - DENTATE and VTA masks are the same for all subjects/runs
# - ITEMPLATE already defines the interaction (INT) internally in FEAT
# - NO absolute / hard-coded paths: everything is relative to this script
#
# Expected layout (relative to this script's directory):
#   ../masks/<MASKS>.nii.gz
#   ../templates/L1_task-<TASK>_model-<MODEL>_type-phph.fsf
#   ../derivatives/fmriprep/sub-<SUB>/func/<BOLD>.nii.gz
#   ../derivatives/fsl/confounds/sub-<SUB>/<CONFOUNDS>.tsv
#   ../derivatives/fsl/sub-<SUB>/   (outputs + extracted timeseries)
#
# Usage:
#   L1stats_phph.sh <SUB> <RUN>
# Example:
#   ./L1stats_phph.sh 1001 01
# ------------------------------------------------------------

# resolve "root" relative to the script location
scriptdir="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
rootdir="$( cd "${scriptdir}/.." >/dev/null 2>&1 && pwd )"

# arguments
model=1
sub="$1"
run="$2"

TASK=rest
sm=0

# one logfile for everyone (relative to repo root)
logfile="${rootdir}/derivatives/fsl/L1_phph.log"
mkdir -p "$(dirname "$logfile")"

echo "[$(date '+%Y-%m-%d %H:%M:%S')] sub=${sub} run=${run} model=${model} task=${TASK} sm=${sm}" | tee -a "$logfile"

# output directory
MAINOUTPUT="${rootdir}/derivatives/fsl/sub-${sub}"
mkdir -p "$MAINOUTPUT"

# ------------------------------------------------------------
# inputs (all relative to rootdir)
# ------------------------------------------------------------

DATA="${rootdir}/derivatives/fmriprep/sub-${sub}/func/sub-${sub}_ses-01_task-${TASK}_run-${run}_space-MNI152NLin2009cAsym_res-2_desc-preproc_bold.nii.gz"
[ -e "$DATA" ] || { echo "Missing BOLD: $DATA" | tee -a "$logfile"; exit 1; }

NVOLUMES="$(fslnvols "$DATA")"

CONFOUNDEVS="${rootdir}/derivatives/fsl/confounds/sub-${sub}/sub-${sub}_ses-01_task-${TASK}_run-${run}_desc-fslConfounds.tsv"
[ -e "$CONFOUNDEVS" ] || { echo "Missing confounds: $CONFOUNDEVS" | tee -a "$logfile"; exit 1; }

DENTATEMASK="${rootdir}/masks/r_dentate_thr25_bin_sub-1001_ses-01_run-01_space-MNI2009cAsym_res-2_bin.nii.gz"
VTAMASK="${rootdir}/masks/VTA_PBP_r_sub-1001_ses-01_run-01_space-MNI2009cAsym_res-2_bin.nii.gz"
[ -e "$DENTATEMASK" ] || { echo "Missing DENTATEMASK mask: $DENTATEMASK" | tee -a "$logfile"; exit 1; }
[ -e "$VTAMASK" ] || { echo "Missing VTAMASK mask: $VTAMASK" | tee -a "$logfile"; exit 1; }

# ------------------------------------------------------------
# extract physiological regressors
# ------------------------------------------------------------

DENTATEPHYS="${MAINOUTPUT}/ts_task-${TASK}_dentate_run-${run}.txt"
VTAPHYS="${MAINOUTPUT}/ts_task-${TASK}_vta_run-${run}.txt"

fslmeants -i "$DATA" -m "$DENTATEMASK" -o "$DENTATEPHYS"
fslmeants -i "$DATA" -m "$VTAMASK" -o "$VTAPHYS"

# ------------------------------------------------------------
# FEAT setup
# ------------------------------------------------------------

TYPE=phph
OUTPUT="${MAINOUTPUT}/L1_task-${TASK}_model-${model}_type-${TYPE}_run-${run}_sm-${sm}"

# skip if already complete
if [ -e "${OUTPUT}.feat/cluster_mask_zstat1.nii.gz" ]; then
  echo "Output exists, skipping: ${OUTPUT}.feat" | tee -a "$logfile"
  exit 0
fi

rm -rf "${OUTPUT}.feat"

ITEMPLATE="${rootdir}/templates/L1_task-${TASK}_model-${model}_type-${TYPE}.fsf"
[ -e "$ITEMPLATE" ] || { echo "Missing FSF template: $ITEMPLATE" | tee -a "$logfile"; exit 1; }

OTEMPLATE="${MAINOUTPUT}/L1_sub-${sub}_task-${TASK}_model-${model}_type-${TYPE}_run-${run}.fsf"

sed -e "s@OUTPUT@${OUTPUT}@g" \
    -e "s@DATA@${DATA}@g" \
    -e "s@CONFOUNDEVS@${CONFOUNDEVS}@g" \
    -e "s@NVOLUMES@${NVOLUMES}@g" \
    -e "s@DENTATEPHYS@${DENTATEPHYS}@g" \
    -e "s@VTAPHYS@${VTAPHYS}@g" \
    < "$ITEMPLATE" > "$OTEMPLATE"

echo "Running FEAT: ${OUTPUT}" | tee -a "$logfile"
feat "$OTEMPLATE"

# ------------------------------------------------------------
# registration fix (fMRIPrep-in-MNI workaround)
# ------------------------------------------------------------

mkdir -p "${OUTPUT}.feat/reg"
ln -sf "$FSLDIR/etc/flirtsch/ident.mat" "${OUTPUT}.feat/reg/example_func2standard.mat"
ln -sf "$FSLDIR/etc/flirtsch/ident.mat" "${OUTPUT}.feat/reg/standard2example_func.mat"
ln -sf "${OUTPUT}.feat/mean_func.nii.gz" "${OUTPUT}.feat/reg/standard.nii.gz"

# ------------------------------------------------------------
# cleanup
# ------------------------------------------------------------

rm -f "${OUTPUT}.feat/stats/res4d.nii.gz"
rm -f "${OUTPUT}.feat/stats/corrections.nii.gz"
rm -f "${OUTPUT}.feat/stats/threshac1.nii.gz"
rm -f "${OUTPUT}.feat/filtered_func_data.nii.gz"
