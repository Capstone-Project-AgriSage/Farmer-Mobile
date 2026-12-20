# Tests

See [the shared AgriSage testing guide](../Backend-Agrisage/TESTING.md).
This repository owns [its selection manifest](testing/plan.json). From `Capstone`:

```powershell
python Backend-Agrisage/scripts/testing/run.py --repo Farmer-Mobile
python Backend-Agrisage/scripts/testing/run.py --repo Farmer-Mobile --tier smoke
python Backend-Agrisage/scripts/testing/run.py --repo Farmer-Mobile --paths lib/features/debt/screens/debt_overview_screen.dart --plan
```

Default is Targeted Regression. Offline execution lists unit/widget files so it
does not load skipped Live/Golden suites. One Flutter process handles the chosen
files; Golden uses one worker and remains opt-in for relevant visual changes or
Full. Keep 320/390 widths, scroll states and large-text tests. No automatic
`--update-goldens`: the outstanding failures remain visible pending design review.

The existing Native credit checkout target now covers three plans in one build,
including consent gates and the persisted plan label. It requires isolated Local
stock/credit fixtures and writes orders there; read the shared guide first.
Do not build Flutter unit and Native targets concurrently in this checkout.

The new stage `LOCAL_DEBT_STAGE=overdue` of `local_debt_ui_test.dart` uses an
isolated Local clone with a 600,000 VND overdue debt and the normal product/
packaging fixture. It checks blocked credit and navigation to repayment without
submitting an order/payment. The default `allocation` stage is unchanged.

See [the exact baseline approval list](testing/GOLDEN_APPROVALS.md): 57 states,
114 images, every decision still pending. Keep the 78 failed assertions visible
until specific designs are approved; do not update all images together.

Local acceptance also has two coordinated targets (never point them at Dev):

- `local_debt_lifecycle_test.dart`, `LOCAL_DEBT_STAGE=rescheduled`: use an
  already delivered 600,000 VND purchase in three 200,000 VND installments.
  Have the Owner reschedule it one month without interest for the added month.
  Set `LOCAL_INSTALLMENT_ORDER`, `LOCAL_DEBT_ID`, `LOCAL_EXPECTED_DUE` (new first
  due date), and `LOCAL_SCHEDULE_INTEREST=6000` for this fixture. The device checks
  the three new dates, principal and original total schedule cost.
- `local_exchange_test.dart`, `LOCAL_EXCHANGE_STAGE=request|completed`: use a
  delivered 600,000 VND CREDIT order and a different product priced at 640,000 VND.
  Set `LOCAL_EXCHANGE_ORDER`, `LOCAL_EXCHANGE_ITEM`, `LOCAL_EXCHANGE_PRODUCT` and
  `LOCAL_EXCHANGE_PACKAGING`; set `LOCAL_EXCHANGE_ID` for `completed`. Select an
  actual QA photo in the Android gallery during `request`. Between stages, the
  Owner approves/dispatches and the assigned driver completes the one-trip
  exchange with photo and store video decider. Reconcile the 40,000 VND new debt,
  unchanged original debt, exchange credit, and both stock movements separately.

Both use `LOCAL_DEMO_PASSWORD` and `API_BASE_URL=http://10.0.2.2:50950`, real Local
HTTP/database and the existing login flow. Run only the relevant stage; no
automatic Golden update, provider writes, or replay of previously accepted stages.
