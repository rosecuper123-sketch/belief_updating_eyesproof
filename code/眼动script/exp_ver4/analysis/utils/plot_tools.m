function plot_tools(edf, trials, pupil_results, gaze_results, blink_results, outDir)
% 汇总可视化: 生成标准分析图表集
%
%   plot_tools(edf, trials, pupil_results, gaze_results, blink_results, outDir)
%
% 输入:
%   outDir - 图表输出目录 (可选, 不指定则仅显示)

    if nargin < 6, outDir = ''; end
    saveFigs = ~isempty(outDir) && exist(outDir, 'dir');

    % ---- 1. 原始轨迹散点图 ----
    figure('Name', 'Eye Movement Overview', 'NumberTitle', 'off');
    subplot(2,2,1);
    plot(edf.Samples.posX, -edf.Samples.posY, '.', 'MarkerSize', 1, 'Color', [0.3 0.3 0.8]);
    axis equal; xlabel('X (pix)'); ylabel('Y (pix)');
    title('Gaze Trajectory (all samples)');

    subplot(2,2,2);
    [tRange, pupil] = edf.getPupilSize();
    plot(tRange, pupil);
    xlabel('Time (ms)'); ylabel('Pupil Size');
    title('Pupil Size Over Time');

    subplot(2,2,[3 4]);
    edf.plotBlinkData();
    title('Blinks & Messages Timeline');

    if saveFigs
        saveas(gcf, fullfile(outDir, '01_overview.png'));
    end

    % ---- 2. 瞳孔总平均时程 ± SE ----
    if ~isempty(pupil_results.grand_avg.time)
        figure('Name', 'Grand Average Pupil Response', 'NumberTitle', 'off');
        ga = pupil_results.grand_avg;
        fill([ga.time, fliplr(ga.time)], ...
             [ga.pupil + ga.se, fliplr(ga.pupil - ga.se)], ...
             [0.7 0.7 0.9], 'EdgeColor', 'none'); hold on;
        plot(ga.time, ga.pupil, 'b-', 'LineWidth', 2);
        xline(0, 'r--', 'Stimulus Onset');
        xlabel('Time from stimulus (ms)');
        ylabel('Pupil change (%)');
        title('Grand Average Pupil Response');
        hold off;
        if saveFigs
            saveas(gcf, fullfile(outDir, '02_pupil_grand_avg.png'));
        end
    end

    % ---- 3. 条件对比: 瞳孔 ----
    if ~isempty(pupil_results.by_condition)
        figure('Name', 'Pupil by Condition', 'NumberTitle', 'off');
        bc = pupil_results.by_condition;
        barData = bc.mean_post_stim_pc;
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), barData);
        ylabel('Mean pupil change (%)');
        title('Post-stimulus Pupil Change by Condition');
        if saveFigs
            saveas(gcf, fullfile(outDir, '03_pupil_by_condition.png'));
        end
    end

    % ---- 4. 条件对比: 注视/眼跳 ----
    if ~isempty(gaze_results.by_condition)
        figure('Name', 'Gaze Metrics by Condition', 'NumberTitle', 'off');
        bc = gaze_results.by_condition;
        subplot(2,2,1);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_fix_dur_ms);
        ylabel('Fixation Duration (ms)'); title('Mean Fixation Duration');
        subplot(2,2,2);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_n_fix);
        ylabel('N Fixations'); title('Mean N Fixations');
        subplot(2,2,3);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_sac_amp_deg);
        ylabel('Saccade Amplitude'); title('Mean Saccade Amplitude');
        subplot(2,2,4);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_n_sac);
        ylabel('N Saccades'); title('Mean N Saccades');
        if saveFigs
            saveas(gcf, fullfile(outDir, '04_gaze_by_condition.png'));
        end
    end

    % ---- 5. 条件对比: 眨眼 ----
    if ~isempty(blink_results.by_condition)
        figure('Name', 'Blink Metrics by Condition', 'NumberTitle', 'off');
        bc = blink_results.by_condition;
        subplot(1,3,1);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_n_blinks);
        ylabel('N Blinks'); title('Mean N Blinks per Trial');
        subplot(1,3,2);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_blink_rate_per_min);
        ylabel('Rate (per min)'); title('Blink Rate');
        subplot(1,3,3);
        bar(categorical(strcat("R", string(bc.round), "-", bc.block_type)), bc.mean_blink_pct);
        ylabel('% time'); title('Blink % of Trial');
        if saveFigs
            saveas(gcf, fullfile(outDir, '05_blink_by_condition.png'));
        end
    end

    fprintf('绘图完毕');
    if saveFigs, fprintf(', 图表保存至 %s', outDir); end
    fprintf('\n');
end
