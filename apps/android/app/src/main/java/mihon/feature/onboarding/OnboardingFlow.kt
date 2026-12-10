package mihon.feature.onboarding

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.ArrowBackIosNew
import soup.compose.material.motion.animation.materialSharedAxisX
import soup.compose.material.motion.animation.rememberSlideDistance
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosDefaults
import tachiyomi.presentation.core.util.collectAsState

const val GETTING_STARTED_URL = "https://yorin.app"

/**
 * The first-run flow, step for step as on iOS: back, progress dots and Skip on top, a page per step and the main
 * button below. Android's storage folder and permissions sit in the Library, Sources and Updates steps.
 */
@Composable
fun OnboardingFlow(
    onFinish: () -> Unit,
    onRestoreBackup: () -> Unit,
) {
    val context = LocalContext.current
    val slideDistance = rememberSlideDistance()
    var step by rememberSaveable { mutableStateOf(OnboardingStep.Welcome) }
    val storagePref = remember { context.appGraph.storagePreferences.baseStorageDirectory }
    val storageDir by storagePref.collectAsState()
    val storageSet = storageDir != storagePref.defaultValue()
    val primary = MaterialTheme.colorScheme.primary

    fun advance() {
        if (step.canLeave(storageSet)) step.next()?.let { step = it }
    }

    BackHandler(enabled = step != OnboardingStep.Welcome) { step.previous()?.let { step = it } }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .background(Brush.verticalGradient(0f to primary.copy(alpha = 0.22f), 0.45f to Color.Transparent)),
    ) {
        Column(modifier = Modifier.fillMaxSize().systemBarsPadding()) {
            Row(
                modifier = Modifier.fillMaxWidth().height(48.dp).padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.weight(1f)) {
                    IconButton(
                        onClick = { step.previous()?.let { step = it } },
                        enabled = step != OnboardingStep.Welcome,
                        modifier = Modifier.alpha(if (step != OnboardingStep.Welcome) 1f else 0f),
                    ) {
                        Icon(
                            imageVector = MaterialSymbols.AutoMirroredRounded.ArrowBackIosNew,
                            contentDescription = stringResource(MR.strings.action_bar_up_description),
                            tint = primary,
                        )
                    }
                }
                ProgressDots(
                    current = step.ordinal,
                    count = OnboardingStep.entries.size,
                    description = stringResource(
                        MR.strings.onboarding_step_of,
                        step.ordinal + 1,
                        OnboardingStep.entries.size,
                    ),
                )
                Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                    if (step.isSkippable && step.canLeave(storageSet)) {
                        TextButton(onClick = ::advance) {
                            Text(stringResource(MR.strings.onboarding_action_skip), fontWeight = FontWeight.Medium)
                        }
                    }
                }
            }
            AnimatedContent(
                targetState = step,
                transitionSpec = {
                    materialSharedAxisX(forward = targetState > initialState, slideDistance = slideDistance)
                },
                modifier = Modifier.weight(1f),
                label = "onboardingStep",
            ) { target ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                    Column(
                        modifier = Modifier
                            .widthIn(max = 520.dp)
                            .fillMaxSize()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = IosDefaults.SectionInset + 8.dp)
                            .padding(top = 16.dp, bottom = 24.dp),
                    ) {
                        when (target) {
                            OnboardingStep.Welcome -> WelcomeStep(isCurrent = step == target)
                            OnboardingStep.Theme -> ThemeStep()
                            OnboardingStep.Sources -> SourcesStep()
                            OnboardingStep.Library -> LibraryStep(
                                storageSet = storageSet,
                                onRestore = onRestoreBackup,
                                onStartFresh = ::advance,
                            )
                            OnboardingStep.Updates -> UpdatesStep()
                            OnboardingStep.Done -> DoneStep()
                        }
                    }
                }
            }
            Column(
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .widthIn(max = 520.dp)
                    .padding(horizontal = 24.dp)
                    .padding(top = 8.dp, bottom = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Button(
                    onClick = { if (step == OnboardingStep.Done) onFinish() else advance() },
                    enabled = step.canLeave(storageSet),
                    shape = RoundedCornerShape(14.dp),
                    colors = ButtonDefaults.buttonColors(),
                    modifier = Modifier.fillMaxWidth().height(52.dp),
                ) {
                    Text(
                        text = stringResource(step.continueTitle),
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
                if (step == OnboardingStep.Welcome) {
                    TextButton(onClick = onFinish) {
                        Text(
                            text = stringResource(MR.strings.onboarding_action_skip_setup),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }
        }
    }
}
