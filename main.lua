-- ============================================================
-- Перекрытие: двойная сетка с П-образным усилением торцов
-- ============================================================

function SetStyleParameterStates(parameters)
    local values = parameters:GetParameterValues()

    -- Управление видимостью группы усиления торцов
    local useEdgeReinforcement = values.General.UseEdgeReinforcement
    parameters:GetParameterGroup("EdgeReinforcement"):SetVisible(useEdgeReinforcement ~= "none")

    -- Управление видимостью фиксаторов
    local useMeshSupports = values.General.UseMeshSupports
    parameters:GetParameterGroup("MeshSupports"):SetVisible(useMeshSupports)
end

-- Создание ряда стержней
function rebarRowParameters(group)
    local layout = RebarRowEdgeProtectionLayout(group.Step)
    return RebarRowParameters(group.RebarStyleId, layout)
end

-- Создание двойной сетки
function meshParameters(styleParameters)
    local longitudinal = rebarRowParameters(styleParameters.LongitudinalRebar)
    local transverse = rebarRowParameters(styleParameters.TransverseRebar)

    local frontMesh = ReinforcingMeshParameters(longitudinal, transverse)
    local backMesh = ReinforcingMeshParameters(longitudinal, transverse)

    return DoubleReinforcingMeshParameters(frontMesh, backMesh)
end

-- П-образное усиление торцов (синхронизированное)
function createEdgeReinforcement(styleParameters)
    local mode = styleParameters.General.UseEdgeReinforcement
    
    if mode == "none" then
        return nil
    end

    local params = styleParameters.EdgeReinforcement

    -- BaseLength = 1 - автоподбор
    local uShaped = UShapedRebarParameters(
        params.RebarStyleId,
        1,
        params.LeftLegLength,
        params.RightLegLength
    )
    uShaped.BendingFactor = params.BendingFactor

    -- Синхронизированная раскладка
    local placeBeforeRebar = params.PositionRelativeToRebar == "before"
    local layout = EdgeReinforcementRebarSyncLayout(placeBeforeRebar)

    -- Выбор селекторов в зависимости от режима
    local selectors = {}
    
    if mode == "all" or mode == "contour" then
        table.insert(selectors, ObjectSideSelector(FloorSide.Side))
    end
    
    if mode == "all" or mode == "openings" then
        table.insert(selectors, VoidingSelector(ModelObjectType.Hole))
        table.insert(selectors, VoidingSelector(ModelObjectType.Opening))
    end

    return EdgeReinforcementParameters(uShaped, layout, selectors)
end

-- Фиксаторы сетки
function createSupports(styleParameters)
    local params = styleParameters.MeshSupports

    -- Высота = 1 - автоподбор
    local chair = RebarChairParameters(
        params.RebarStyleId,
        params.BaseLength,
        params.LegLength,
        1
    )
    chair.BendingFactor = params.BendingFactor

    local layout = ReinforcingMeshSupportsDistanceLayout(
        params.HorizontalStep,
        params.VerticalStep
    )

    if params.UseChessOrder then
        layout.Displacements = {0, params.HorizontalStep / 2}
    end

    return ReinforcingMeshSupportsParameters(chair, layout)
end

-- Основная функция
function CreateObjectReinforcement(object, styleParameters)
    local clearCoverRules = {
        { ObjectSideSelector(FloorSide.Top), styleParameters.ClearCover.Top },
        { ObjectSideSelector(FloorSide.Bottom), styleParameters.ClearCover.Bottom },
        { ObjectSideSelector(FloorSide.Side), styleParameters.ClearCover.Side }
    }

    local meshParams = meshParameters(styleParameters)

    if styleParameters.General.UseMeshSupports then
        meshParams.Supports = createSupports(styleParameters)
    end

    return CreateDoubleReinforcingMeshInBaseLayer(
        object,
        clearCoverRules,
        meshParams,
        createEdgeReinforcement(styleParameters)
    )
end