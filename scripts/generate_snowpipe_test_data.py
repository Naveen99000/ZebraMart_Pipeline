
"""
ZebraMart
Step 388.20.17
Deterministic multi-entity Snowpipe integration fixtures.
"""

import csv
from pathlib import Path

import yaml


PROJECT_ROOT = Path(__file__).resolve().parent.parent
OUTPUT_DIR = PROJECT_ROOT / "data" / "snowpipe"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

with open(
    PROJECT_ROOT / "config" / "entities.yaml",
    encoding="utf-8"
) as file:
    CONFIG = yaml.safe_load(file)["entities"]


DATASETS = {

    "CUSTOMERS": [

        ["SP26_CUST_001", "Arjun", "Rao",
         "arjun@example.com", "9876501001",
         "Hyderabad", 1],

        ["SP26_CUST_002", "Priya", "Sharma",
         "priya@example.com", "9876501002",
         "Bangalore", 1],

        ["SP26_CUST_003", "Rahul", "Reddy",
         "rahul@example.com", "9876501003",
         "Chennai", 1],

        ["SP26_CUST_004", "Sneha", "Patel",
         "sneha@example.com", "9876501004",
         "Pune", 1],

        # Invalid email
        ["SP26_CUST_005", "Kiran", "Das",
         "invalid-email", "9876501005",
         "Hyderabad", 1],
    ],

    "RESTAURANTS": [

        ["SP26_REST_001", "Zebra Spice Kitchen",
         "Arun Rao", "spice@example.com",
         "Hyderabad", "ACTIVE", 1],

        ["SP26_REST_002", "Zebra Green Cafe",
         "Meera Shah", "green@example.com",
         "Bangalore", "ACTIVE", 1],

        ["SP26_REST_003", "Zebra Coastal Foods",
         "Ravi Kumar", "coastal@example.com",
         "Chennai", "ACTIVE", 1],

        ["SP26_REST_004", "Zebra Urban Bistro",
         "Anil Patel", "urban@example.com",
         "Pune", "ACTIVE", 1],

        # Invalid email
        ["SP26_REST_005", "Zebra Test Restaurant",
         "Test Owner", "invalid-email",
         "Hyderabad", "ACTIVE", 1],
    ],

    "FOOD_CATEGORIES": [

        ["SP26_CAT_001", "Rice Dishes",
         "Rice based meals", "ACTIVE", 1],

        ["SP26_CAT_002", "Healthy Meals",
         "Healthy food options", "ACTIVE", 1],

        ["SP26_CAT_003", "Seafood Specials",
         "Coastal seafood dishes", "ACTIVE", 1],

        ["SP26_CAT_004", "Breakfast Specials",
         "Breakfast food options", "ACTIVE", 1],

        # Missing category name
        ["SP26_CAT_005", "",
         "Invalid test category", "ACTIVE", 1],
    ],

    "MENU_ITEMS": [

        ["SP26_ITEM_001", "SP26_REST_001",
         "SP26_CAT_001", "Chicken Biryani",
         "NON_VEG", "ACTIVE", 1],

        ["SP26_ITEM_002", "SP26_REST_002",
         "SP26_CAT_002", "Green Salad",
         "VEGAN", "ACTIVE", 1],

        ["SP26_ITEM_003", "SP26_REST_003",
         "SP26_CAT_003", "Fish Curry",
         "NON_VEG", "ACTIVE", 1],

        ["SP26_ITEM_004", "SP26_REST_004",
         "SP26_CAT_004", "Masala Dosa",
         "VEG", "ACTIVE", 1],

        # References quarantined restaurant
        ["SP26_ITEM_005", "SP26_REST_005",
         "SP26_CAT_001", "Test Rice Meal",
         "VEG", "ACTIVE", 1],
    ],

    "MENU_ITEM_PRICES": [

        ["SP26_PRICE_001", "SP26_ITEM_001",
         "249.00", "INR", "2026-11-28",
         "TRUE", 1],

        ["SP26_PRICE_002", "SP26_ITEM_002",
         "159.00", "INR", "2026-11-28",
         "TRUE", 1],

        ["SP26_PRICE_003", "SP26_ITEM_003",
         "299.00", "INR", "2026-11-28",
         "TRUE", 1],

        ["SP26_PRICE_004", "SP26_ITEM_004",
         "89.00", "INR", "2026-11-28",
         "TRUE", 1],

        # Invalid negative price
        ["SP26_PRICE_005", "SP26_ITEM_001",
         "-50.00", "INR", "2026-11-29",
         "FALSE", 1],
    ],
}


def main():

    total_records = 0

    for entity, rows in DATASETS.items():

        entity_config = CONFIG[entity]
        columns = entity_config["columns"]

        filename = (
            f"{entity.lower()}_delta_"
            "snowpipe_integration_v1.csv"
        )

        output_file = OUTPUT_DIR / filename

        if output_file.exists():
            raise FileExistsError(
                f"Refusing to overwrite: {output_file}"
            )

        for row in rows:
            if len(row) != len(columns):
                raise ValueError(
                    f"Column mismatch in {entity}"
                )

        with output_file.open(
            "x",
            encoding="utf-8",
            newline=""
        ) as file:

            writer = csv.writer(
                file,
                lineterminator="\n"
            )

            writer.writerow(columns)
            writer.writerows(rows)

        total_records += len(rows)

        print(
            f"{entity}: "
            f"{len(rows)} records | "
            f"{output_file.name}"
        )

    print("-" * 60)
    print(f"Files generated: {len(DATASETS)}")
    print(f"Total records: {total_records}")
    print(f"Output directory: {OUTPUT_DIR}")


if __name__ == "__main__":
    main()
