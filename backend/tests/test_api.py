import unittest
from datetime import date
from unittest.mock import patch

from fastapi.testclient import TestClient

from backend.app import main


USER_ID = "00000000-0000-0000-0000-000000000099"
SHOP_ID = "00000000-0000-0000-0000-000000000010"
PRODUCT_ID = "00000000-0000-0000-0000-000000000001"

USER = {
    "id": USER_ID,
    "email": "owner@example.com",
    "user_metadata": {
        "shop_name": "Test Shop",
        "owner_name": "Test Owner",
        "location": "Lusaka",
        "business_type": "Boutique",
    },
}
SHOP = {
    "id": SHOP_ID,
    "owner_id": USER_ID,
    "name": "Test Shop",
    "owner_name": "Test Owner",
    "phone": "",
    "location": "Lusaka",
    "business_type": "Boutique",
}

EMPLOYEE_USER = {
    "id": "00000000-0000-0000-0000-000000000098",
    "email": "employee@example.com",
    "user_metadata": {"shop_id": SHOP_ID, "role": "employee", "display_name": "Staff"},
}


class ApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.client = TestClient(main.app)
        main.app.dependency_overrides[main.current_user] = lambda: USER
        main.app.dependency_overrides[main._bearer_token] = lambda: "test-token"
        main.app.dependency_overrides[main.current_user_role] = lambda: "owner"

    def tearDown(self) -> None:
        main.app.dependency_overrides.clear()
        self.client.close()

    def test_health_does_not_require_supabase_credentials(self) -> None:
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"status": "ok"})

    def test_auth_confirmation_page_prompts_user_to_return_to_app(self) -> None:
        response = self.client.get("/auth/confirmed")
        self.assertEqual(response.status_code, 200)
        self.assertIn("text/html", response.headers["content-type"])
        self.assertIn("Return to Malonda Yanga", response.text)

    def test_password_recovery_page_accepts_new_password(self) -> None:
        response = self.client.get("/auth/recovery")
        self.assertEqual(response.status_code, 200)
        self.assertIn("/auth/password", response.text)
        self.assertIn("Update password", response.text)

    def test_register_handles_email_confirmation_without_session(self) -> None:
        async def fake_request(method, path, **kwargs):
            self.assertEqual(path, "/auth/v1/signup")
            self.assertEqual(
                kwargs["params"]["redirect_to"],
                main.get_settings().auth_redirect_url,
            )
            self.assertEqual(kwargs["body"]["data"]["shop_name"], "Test Shop")
            return {"id": USER_ID, "email": "owner@example.com"}

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/auth/register",
                json={
                    "shop_name": "Test Shop",
                    "owner_name": "Test Owner",
                    "email": "owner@example.com",
                    "password": "secure-pass-123",
                    "location": "Lusaka",
                    "business_type": "Boutique",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["requires_email_confirmation"])
        self.assertIsNone(response.json()["shop"])

    def test_login_returns_session_and_shop(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/auth/v1/token":
                return {
                    "user": USER,
                    "access_token": "access",
                    "refresh_token": "refresh",
                }
            if path == "/rest/v1/shop_users":
                return [{"role": "owner"}]
            if path == "/rest/v1/shops":
                self.assertEqual(kwargs["token"], "access")
                return [SHOP]
            self.fail(f"Unexpected Supabase request: {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/auth/login",
                json={"email": "owner@example.com", "password": "secure-pass-123"},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["shop"]["id"], SHOP_ID)
        self.assertEqual(response.json()["access_token"], "access")
        self.assertFalse(response.json()["requires_email_confirmation"])

    def test_login_accepts_shared_company_email_for_staff(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/auth/v1/token":
                email = kwargs["body"]["email"]
                if email == "company@example.com":
                    raise main.HTTPException(
                        status_code=400, detail="Invalid login credentials"
                    )
                self.assertEqual(email, "company+staff-abc123@example.com")
                return {
                    "user": EMPLOYEE_USER,
                    "access_token": "access",
                    "refresh_token": "refresh",
                }
            if path == "/rest/v1/shop_users" and kwargs.get("admin"):
                self.assertEqual(
                    kwargs["params"]["login_email"], "eq.company@example.com"
                )
                return [
                    {
                        "login_email": "company@example.com",
                        "auth_email": "company+staff-abc123@example.com",
                    }
                ]
            if path == "/rest/v1/shop_users":
                return [{"role": "employee"}]
            if path == "/rest/v1/shops":
                return [SHOP]
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/auth/login",
                json={"email": "company@example.com", "password": "staff-pass-123"},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["user"]["role"], "employee")

    def test_supplier_create_scopes_insert_to_signed_in_shop(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/suppliers":
                self.assertEqual(method, "POST")
                self.assertEqual(kwargs["body"]["shop_id"], SHOP_ID)
                self.assertEqual(kwargs["body"]["name"], "Textile House")
                return [{"id": "supplier-id", **kwargs["body"]}]
            self.fail(f"Unexpected Supabase request: {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/suppliers",
                json={
                    "name": "  Textile House  ",
                    "contact_name": "A. Supplier",
                    "phone": "+260 97 000 0000",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["name"], "Textile House")
        self.assertEqual(response.json()["shop_id"], SHOP_ID)

    def test_supplier_update_and_delete_are_shop_scoped(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/suppliers":
                self.assertEqual(kwargs["params"]["shop_id"], f"eq.{SHOP_ID}")
                if method == "PATCH":
                    self.assertEqual(kwargs["body"]["phone"], "+260 97 000 0001")
                    return [{"id": "supplier-id", "phone": "+260 97 000 0001"}]
                if method == "DELETE":
                    return [{"id": "supplier-id"}]
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            updated = self.client.patch(
                "/suppliers/supplier-id",
                json={"phone": "+260 97 000 0001"},
            )
            deleted = self.client.delete("/suppliers/supplier-id")

        self.assertEqual(updated.status_code, 200)
        self.assertEqual(deleted.status_code, 200)
        self.assertTrue(deleted.json()["deleted"])

    def test_product_image_upload_is_scoped_to_owned_product(self) -> None:
        image_url = (
            f"{main.get_settings().supabase_url}/storage/v1/object/public/"
            f"product-images/{SHOP_ID}/{PRODUCT_ID}.png"
        )

        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/products" and method == "GET":
                return [{"id": PRODUCT_ID}]
            if path == "/rest/v1/products" and method == "PATCH":
                self.assertEqual(kwargs["body"]["image_url"], image_url)
                return [{"id": PRODUCT_ID}]
            self.fail(f"Unexpected Supabase request: {method} {path}")

        async def fake_upload(path, **kwargs):
            self.assertEqual(path, f"product-images/{SHOP_ID}/{PRODUCT_ID}.png")
            self.assertEqual(kwargs["content"], b"test-image")

        with (
            patch.object(main, "supabase_request", side_effect=fake_request),
            patch.object(main, "supabase_upload", side_effect=fake_upload),
        ):
            response = self.client.put(
                f"/products/{PRODUCT_ID}/image",
                json={
                    "content_type": "image/png",
                    "image_base64": "dGVzdC1pbWFnZQ==",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["image_url"], image_url)

    def test_create_sale_uses_transactional_supabase_rpc(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/rpc/create_shop_sale":
                self.assertEqual(kwargs["body"]["p_shop_id"], SHOP_ID)
                self.assertEqual(kwargs["body"]["p_items"][0]["product_id"], PRODUCT_ID)
                return {
                    "id": "sale-id",
                    "subtotal": 240,
                    "discount": 24,
                    "total": 216,
                    "payment_method": "Cash",
                }
            self.fail(f"Unexpected Supabase request: {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/sales",
                json={
                    "discount_percent": 10,
                    "payment_method": "Cash",
                    "items": [{"product_id": PRODUCT_ID, "quantity": 2}],
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["total"], 216)

    def test_delete_sale_is_scoped_to_signed_in_shop(self) -> None:
        restored: dict[str, int] = {}

        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/sales" and method == "GET":
                self.assertEqual(kwargs["params"]["id"], "eq.sale-id")
                self.assertEqual(kwargs["params"]["shop_id"], f"eq.{SHOP_ID}")
                return [{"id": "sale-id"}]
            if path == "/rest/v1/sales":
                self.assertEqual(method, "DELETE")
                self.assertEqual(kwargs["params"]["id"], "eq.sale-id")
                self.assertEqual(kwargs["params"]["shop_id"], f"eq.{SHOP_ID}")
                return [{"id": "sale-id"}]
            if path == "/rest/v1/sale_items":
                self.assertEqual(kwargs["params"]["sale_id"], "eq.sale-id")
                return [{"product_id": PRODUCT_ID, "quantity": 3}]
            if path == "/rest/v1/products" and method == "GET":
                self.assertEqual(kwargs["params"]["id"], f"eq.{PRODUCT_ID}")
                self.assertEqual(kwargs["params"]["shop_id"], f"eq.{SHOP_ID}")
                return [{"quantity": 5}]
            if path == "/rest/v1/products":
                self.assertEqual(method, "PATCH")
                self.assertEqual(kwargs["body"], {"quantity": 8})
                restored["quantity"] = kwargs["body"]["quantity"]
                return [{"id": PRODUCT_ID}]
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.delete("/sales/sale-id")

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["deleted"])
        self.assertEqual(restored["quantity"], 8)

    def test_create_return_persists_each_item_resolution_and_totals(self) -> None:
        created_return: dict = {}
        created_items: list[dict] = []
        refund_data: dict = {}

        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/sales":
                return [
                    {
                        "id": "sale-id",
                        "customer_name": "Customer",
                        "customer_phone": "",
                    }
                ]
            if path == "/rest/v1/rpc/get_return_eligibility":
                return [
                    {
                        "sale_item_id": "sale-item-refund",
                        "eligible_quantity": 1,
                        "unit_price": 100,
                    },
                    {
                        "sale_item_id": "sale-item-credit",
                        "eligible_quantity": 1,
                        "unit_price": 200,
                    },
                ]
            if path == "/rest/v1/rpc/generate_return_reference":
                return "RET-001"
            if path == "/rest/v1/sales_returns":
                created_return.update(kwargs["body"])
                return [{"id": "return-id", **kwargs["body"]}]
            if path == "/rest/v1/sales_return_items":
                created_items.extend(kwargs["body"])
                return [
                    {"id": f"return-item-{index}", **item}
                    for index, item in enumerate(kwargs["body"], start=1)
                ]
            if path == "/rest/v1/return_refunds":
                refund_data.update(kwargs["body"])
                return [{"id": "refund-id", **kwargs["body"]}]
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.post(
                "/returns",
                json={
                    "original_sale_id": "sale-id",
                    "return_type": "mixed",
                    "items": [
                        {
                            "original_sale_item_id": "sale-item-refund",
                            "return_quantity": 1,
                            "return_type": "refund",
                            "return_reason": "wrong_size",
                            "item_condition": "good",
                            "stock_destination": "available",
                        },
                        {
                            "original_sale_item_id": "sale-item-credit",
                            "return_quantity": 1,
                            "return_type": "store_credit",
                            "return_reason": "changed_mind",
                            "item_condition": "good",
                            "stock_destination": "available",
                        },
                    ],
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["return_type"], "mixed")
        self.assertEqual(response.json()["total_refund_amount"], "100")
        self.assertEqual(response.json()["store_credit_amount"], "200")
        self.assertEqual(response.json()["items"][0]["id"], "return-item-1")
        self.assertEqual(created_return["return_type"], "mixed")
        self.assertEqual(
            [item["return_type"] for item in created_items],
            ["refund", "store_credit"],
        )
        self.assertEqual(created_items[0]["line_refund_amount"], "100")
        self.assertEqual(created_items[1]["line_refund_amount"], "0")
        self.assertEqual(refund_data["amount"], "100")

    def test_reports_aggregate_selected_shop_sales_and_cost(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/sales":
                return [
                    {
                        "id": "sale-id",
                        "sold_at": "2026-11-09T08:00:00+00:00",
                        "total": 240,
                        "discount": 24,
                        "payment_method": "Cash",
                    }
                ]
            if path == "/rest/v1/sale_items":
                self.assertEqual(
                    kwargs["params"]["select"],
                    "id,sale_id,product_id,product_name,quantity,unit_price,"
                    "unit_cost,variant_id,size,color",
                )
                return [
                    {
                        "id": "sale-item-id",
                        "sale_id": "sale-id",
                        "product_id": PRODUCT_ID,
                        "product_name": "T-Shirt",
                        "quantity": 2,
                        "unit_price": 120,
                        "unit_cost": 80,
                        "variant_id": "variant-id",
                        "size": "M",
                        "color": "Black",
                    }
                ]
            if path == "/rest/v1/sales_returns":
                return []
            if path == "/rest/v1/products":
                return [
                    {
                        "id": PRODUCT_ID,
                        "name": "T-Shirt",
                        "category": "T-Shirts",
                        "quantity": 8,
                    }
                ]
            if path == "/rest/v1/expenses":
                return []
            self.fail(f"Unexpected Supabase request: {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.get(
                "/reports",
                params={"start_date": "2026-11-09", "end_date": "2026-11-09"},
            )

        self.assertEqual(response.status_code, 200)
        report = response.json()
        self.assertEqual(report["total_sales"], 240)
        self.assertEqual(report["total_cost"], 160)
        self.assertEqual(report["total_discounts"], 24)
        self.assertEqual(report["net_profit"], 80)
        self.assertEqual(report["top_products"][0]["quantity"], 2)
        self.assertEqual(report["items"][0]["variant_id"], "variant-id")
        self.assertEqual(report["items"][0]["size"], "M")
        self.assertEqual(report["items"][0]["color"], "Black")

    def test_reports_hide_only_fully_refunded_sales_from_sales_log(self) -> None:
        sales = [
            {
                "id": "sale-fully-refunded",
                "sold_at": "2026-11-09T08:00:00+00:00",
                "total": 300,
                "discount": 0,
                "payment_method": "Cash",
            },
            {
                "id": "sale-partially-refunded",
                "sold_at": "2026-11-09T09:00:00+00:00",
                "total": 200,
                "discount": 0,
                "payment_method": "Cash",
            },
        ]
        sale_items = [
            {
                "id": "full-item-a",
                "sale_id": "sale-fully-refunded",
                "product_id": PRODUCT_ID,
                "product_name": "T-Shirt",
                "quantity": 2,
                "unit_price": 100,
                "unit_cost": 50,
                "variant_id": None,
                "size": "",
                "color": "",
            },
            {
                "id": "full-item-b",
                "sale_id": "sale-fully-refunded",
                "product_id": PRODUCT_ID,
                "product_name": "T-Shirt",
                "quantity": 1,
                "unit_price": 100,
                "unit_cost": 50,
                "variant_id": None,
                "size": "",
                "color": "",
            },
            {
                "id": "partial-item",
                "sale_id": "sale-partially-refunded",
                "product_id": PRODUCT_ID,
                "product_name": "T-Shirt",
                "quantity": 2,
                "unit_price": 100,
                "unit_cost": 50,
                "variant_id": None,
                "size": "",
                "color": "",
            },
        ]

        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/sales":
                return sales
            if path == "/rest/v1/sale_items":
                return sale_items
            if path == "/rest/v1/sales_returns":
                self.assertEqual(
                    kwargs["params"]["original_sale_id"],
                    "in.(sale-fully-refunded,sale-partially-refunded)",
                )
                return [
                    {"id": "return-1", "original_sale_id": "sale-fully-refunded"},
                    {"id": "return-2", "original_sale_id": "sale-fully-refunded"},
                    {
                        "id": "return-partial",
                        "original_sale_id": "sale-partially-refunded",
                    },
                ]
            if path == "/rest/v1/sales_return_items":
                return [
                    {
                        "original_sale_item_id": "full-item-a",
                        "return_quantity": 1,
                        "return_type": "refund",
                    },
                    {
                        "original_sale_item_id": "full-item-a",
                        "return_quantity": 1,
                        "return_type": "refund",
                    },
                    {
                        "original_sale_item_id": "full-item-b",
                        "return_quantity": 1,
                        "return_type": "refund",
                    },
                    {
                        "original_sale_item_id": "partial-item",
                        "return_quantity": 1,
                        "return_type": "refund",
                    },
                ]
            if path == "/rest/v1/products":
                return [
                    {
                        "id": PRODUCT_ID,
                        "name": "T-Shirt",
                        "category": "Clothing",
                        "sub_category": "T-Shirts",
                        "quantity": 3,
                    }
                ]
            if path == "/rest/v1/expenses":
                return []
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.get(
                "/reports",
                params={"start_date": "2026-11-09", "end_date": "2026-11-09"},
            )

        self.assertEqual(response.status_code, 200)
        report = response.json()
        self.assertEqual(
            [sale["id"] for sale in report["sales"]],
            ["sale-partially-refunded"],
        )
        self.assertEqual(report["sale_count"], 2)
        self.assertEqual(report["total_sales"], 500)

    def test_inventory_stock_movements_are_shop_scoped_and_period_filtered(self) -> None:
        movements = [
            {
                "product_id": PRODUCT_ID,
                "variant_id": "variant-id",
                "movement_type": "sale",
                "quantity_delta": -2,
                "created_at": "2026-12-01T10:00:00+00:00",
                "sale_id": "sale-id",
            }
        ]

        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/stock_movements":
                self.assertEqual(method, "GET")
                self.assertEqual(kwargs["params"]["shop_id"], f"eq.{SHOP_ID}")
                self.assertEqual(
                    kwargs["params"]["created_at"],
                    f"gte.{main._zambia_boundary(date(2026, 12, 1))}",
                )
                self.assertEqual(kwargs["params"]["order"], "created_at.asc,id.asc")
                self.assertEqual(kwargs["params"]["limit"], "1000")
                self.assertEqual(kwargs["params"]["offset"], "0")
                return movements
            self.fail(f"Unexpected Supabase request: {method} {path}")

        with patch.object(main, "supabase_request", side_effect=fake_request):
            response = self.client.get(
                "/inventory/stock-movements",
                params={"start_date": "2026-12-01"},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), movements)

    def test_reports_subtracts_expenses_for_employee(self) -> None:
        async def fake_request(method, path, **kwargs):
            if path == "/rest/v1/shops":
                return [SHOP]
            if path == "/rest/v1/sales":
                return [
                    {
                        "id": "sale-id",
                        "sold_at": "2026-11-09T08:00:00+00:00",
                        "total": 240,
                        "discount": 24,
                        "payment_method": "Cash",
                    }
                ]
            if path == "/rest/v1/sale_items":
                return [
                    {
                        "id": "sale-item-id",
                        "sale_id": "sale-id",
                        "product_id": PRODUCT_ID,
                        "product_name": "T-Shirt",
                        "quantity": 2,
                        "unit_price": 120,
                        "unit_cost": 80,
                    }
                ]
            if path == "/rest/v1/sales_returns":
                return []
            if path == "/rest/v1/products":
                return [
                    {
                        "id": PRODUCT_ID,
                        "name": "T-Shirt",
                        "category": "T-Shirts",
                        "quantity": 8,
                    }
                ]
            if path == "/rest/v1/expenses":
                self.assertTrue(kwargs.get("admin"))
                return [{"category": "Rent", "amount": 40}]
            self.fail(f"Unexpected Supabase request: {path}")

        main.app.dependency_overrides[main.current_user] = lambda: EMPLOYEE_USER
        main.app.dependency_overrides[main.current_user_role] = lambda: "employee"
        try:
            with patch.object(main, "supabase_request", side_effect=fake_request):
                response = self.client.get(
                    "/reports",
                    params={"start_date": "2026-11-09", "end_date": "2026-11-09"},
                )
        finally:
            main.app.dependency_overrides[main.current_user] = lambda: USER
            main.app.dependency_overrides[main.current_user_role] = lambda: "owner"

        self.assertEqual(response.status_code, 200)
        report = response.json()
        self.assertEqual(report["total_sales"], 240)
        self.assertEqual(report["total_expenses"], 40)
        self.assertEqual(report["expense_breakdown"], {"Rent": 40})
        self.assertEqual(report["net_profit"], report["gross_profit"] - 40)

    def test_expenses_rejected_for_employee(self) -> None:
        main.app.dependency_overrides[main.current_user] = lambda: EMPLOYEE_USER
        main.app.dependency_overrides[main.current_user_role] = lambda: "employee"
        try:
            response = self.client.get(
                "/expenses",
                params={"start_date": "2026-11-09", "end_date": "2026-11-09"},
            )
        finally:
            main.app.dependency_overrides[main.current_user] = lambda: USER
            main.app.dependency_overrides[main.current_user_role] = lambda: "owner"

        self.assertEqual(response.status_code, 403)

    def test_login_rejects_malformed_email(self) -> None:
        response = self.client.post(
            "/auth/login",
            json={"email": "not-an-email", "password": "secure-pass-123"},
        )
        self.assertEqual(response.status_code, 422)


if __name__ == "__main__":
    unittest.main()
