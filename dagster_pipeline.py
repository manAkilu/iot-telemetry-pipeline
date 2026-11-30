import subprocess
import sys
from pathlib import Path

from dagster import AssetExecutionContext, AssetKey, Definitions, asset
from dagster_dbt import DagsterDbtTranslator, DbtCliResource, DbtProject, dbt_assets

ROOT = Path(__file__).parent
OUTPUT = ROOT / "output"
DBT_DIR = ROOT / "dbt_iot"

dbt_project = DbtProject(project_dir=DBT_DIR, profiles_dir=DBT_DIR)
dbt_project.prepare_if_dev()


@asset
def raw_readings():
    """Run the sensor simulator.

    Writes raw_readings.csv and spike_truth.csv into the output folder,
    the same way the Docker image does (scripts run from the output folder).
    """
    OUTPUT.mkdir(exist_ok=True)
    subprocess.run(
        [sys.executable, str(ROOT / "simulate_sensors.py")],
        cwd=OUTPUT,
        check=True,
    )


class IotTranslator(DagsterDbtTranslator):
    """Tell Dagster that bronze_readings depends on the simulator asset."""

    def get_asset_spec(self, manifest, unique_id, project):
        spec = super().get_asset_spec(manifest, unique_id, project)
        if unique_id == "model.iot.bronze_readings":
            return spec.merge_attributes(deps=[AssetKey("raw_readings")])
        return spec


@dbt_assets(
    manifest=dbt_project.manifest_path,
    dagster_dbt_translator=IotTranslator(),
)
def iot_dbt_assets(context: AssetExecutionContext, dbt: DbtCliResource):
    """Every dbt model and seed as a Dagster asset. Runs dbt build, tests included."""
    yield from dbt.cli(["build"], context=context).stream()


defs = Definitions(
    assets=[raw_readings, iot_dbt_assets],
    resources={"dbt": DbtCliResource(project_dir=dbt_project)},
)
