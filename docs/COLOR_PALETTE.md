# UI colour palette

Source: the 20 exported screens in `ui/`. The hex values below come from the
embedded screen markup and CSS. The two `8 Home` exports show the same design.
Flutter constants are in `app/lib/theme/app_colors.dart`.

| Role in the screens | Hex | Flutter token |
| --- | --- | --- |
| Main dark background, dark button text | `#063D23` | `forest` |
| Text on white cards | `#0E1F16` | `ink` |
| Cards and text on dark backgrounds | `#FFFFFF` | `white` |
| Primary action fill | `#5BE08A` | `mint` |
| Secondary action fill, light highlight | `#B7F2C8` | `paleMint` |
| Totals and selected green controls | `#0B7A3B` | `leaf` |
| Darkest decorative background | `#021F11` | `deepForest` |
| Green illustration surface | `#0E5232` | `forestSurface` |
| Splash illustration bars | `#2FA562` | `illustrationGreen` |
| Secondary text on dark backgrounds | `#B9D8C6` | `mutedMint` |
| Loading placeholders | `#CBE8D7` | `softMint` |
| Secondary text on light backgrounds | `#4B6355` | `mutedText` |
| Secondary borders and fills | `#3D7A58` | `subduedGreen` |
| Quotation page background | `#E8F7EE` | `pageGreen` |
| Inset detail surface | `#F2FBF5` | `insetGreen` |
| Light decorative green | `#9FD3B5` | `lightGreen` |
| Light decorative tint | `#E3EFE8` | `tintGreen` |
| Keyboard focus outline | `#F4C542` | `focusGold` |
| Missing-price prompt background | `#FFF0C2` | `questionGold` |
| Missing-price prompt text | `#8A5300` | `questionText` |
| Dark amber text accent | `#6B4500` | `darkQuestionText` |
| Delete action | `#A3271B` | `destructive` |

The designs also use `rgba(0,0,0,.35)` for an overlay. This is an alpha
variant of black, not a separate brand colour. The HTML exports are design
references; their sample quote values and demo interactions are not app data.
