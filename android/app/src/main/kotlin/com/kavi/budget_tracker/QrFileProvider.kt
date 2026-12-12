package com.kavi.budget_tracker

import androidx.core.content.FileProvider

/** Own subclass so it never clashes with a plugin's FileProvider in the merged manifest. */
class QrFileProvider : FileProvider()
