resource "honeycombio_dataset" "datasets" {
  for_each = local.datasets

  name             = each.value.name
  description      = each.value.description
  delete_protected = each.value.delete_protected
}
